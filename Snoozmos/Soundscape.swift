import AVFAudio
import Observation
import QuartzCore

/// Plays the two tracks, crossfades between them, breathes with the journey and always
/// ends in silence. Off unless the viewer asks for it.
@MainActor
@Observable
final class Soundscape {
    private enum Scene { case entrance, journey, rescue }

    private(set) var timer = SoundTimer.off
    /// False in a build without the recordings.
    let isAvailable: Bool

    @ObservationIgnored private let session: Session
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var entrance: LoopingTrack?
    @ObservationIgnored private var journey: LoopingTrack?
    @ObservationIgnored private var isRescue = false
    @ObservationIgnored private var isInterrupted = false
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(session: Session) {
        self.session = session
        // Loop points come from the recordings themselves. The entrance overlaps its last six
        // seconds. The long track has faded by 4:22 and is silent from 4:36, so it overlaps there.
        entrance = LoopingTrack(name: "Veil-of-Night", type: "wav", loopEnd: 36, overlap: 6, isFiltered: false)
        journey = LoopingTrack(name: "low-tide-satellites-clean", type: "mp3", loopEnd: 276, overlap: 14, isFiltered: true)
        isAvailable = entrance != nil && journey != nil
        entrance?.connect(to: engine)
        journey?.connect(to: engine)
        observeSystem()
    }

    // MARK: Choices

    func choose(_ choice: SoundTimer) {
        timer = isAvailable ? choice : .off
        guard timer != .off else { return fadeOut() }
        play(session.stage == .entrance ? .entrance : .journey)
    }

    func toggle() { choose(timer == .off ? .tenMinutes : .off) }

    func stageChanged(to stage: Session.Stage) {
        switch stage {
        case .entering where timer != .off: play(.journey)
        case .rescue where timer != .off: play(.rescue)
        case .waking: choose(.off)
        default: break
        }
    }

    // MARK: Playback

    private func play(_ scene: Scene) {
        guard let next = scene == .entrance ? entrance : journey,
              let previous = scene == .entrance ? journey : entrance else { return }
        let now = CACurrentMediaTime()
        previous.envelope = previous.envelope?.stopping(at: now)

        let level = next.envelope?.level(at: now) ?? 0
        next.envelope = scene == .rescue
            ? SoundEnvelope(startsAt: now, from: level, peak: 0.32, fadeIn: 10, endsAt: now + Rescue.soundEnds, fadeOut: 90)
            : SoundEnvelope(startsAt: now, from: level, endsAt: now + timer.duration)
        isRescue = scene == .rescue
        startIfNeeded()
    }

    private func fadeOut() {
        let now = CACurrentMediaTime()
        for track in [entrance, journey] { track?.envelope = track?.envelope?.stopping(at: now) }
    }

    private func startIfNeeded() {
        guard !isInterrupted else { return }
        do {
            if !engine.isRunning {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                try engine.start()
            }
        } catch {
            return stop()
        }
        for track in [entrance, journey] where track?.envelope != nil { track?.play() }
        guard clock == nil else { return }
        let clock = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    private func tick() {
        let now = CACurrentMediaTime()
        for track in [entrance, journey] {
            guard let track, let envelope = track.envelope else { continue }
            if now >= envelope.endsAt {
                track.stop()
                track.envelope = nil
            } else {
                track.update(level: envelope.level(at: now), tone: tone)
            }
        }
        if entrance?.envelope == nil, journey?.envelope == nil { stop() }
    }

    private var tone: BreathTone {
        if isRescue, let time = session.rescueTime { return .rescue(at: time) }
        if let time = session.journeyTime { return .journey(at: time) }
        return .open
    }

    /// Everything off, with nothing left running to keep the app awake.
    private func stop() {
        clock?.invalidate()
        clock = nil
        for track in [entrance, journey] {
            track?.stop()
            track?.envelope = nil
        }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isRescue = false
        timer = .off
    }

    // MARK: System

    private func observeSystem() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interrupted(began: type == .began, mayResume: options.contains(.shouldResume)) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            // Headphones came out: never carry on through the speaker beside someone asleep.
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.stop() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        })
    }

    private func interrupted(began: Bool, mayResume: Bool) {
        guard clock != nil || isInterrupted else { return }
        if began {
            isInterrupted = true
            clock?.invalidate()
            clock = nil
            for track in [entrance, journey] { track?.pause() }
            engine.pause()
        } else {
            isInterrupted = false
            if mayResume { restart() } else { stop() }
        }
    }

    private func restart() {
        guard timer != .off, !isInterrupted else { return }
        for track in [entrance, journey] { track?.pause() }
        startIfNeeded()
    }
}

/// One recording that loops by overlapping its end with its own beginning. Streams from
/// disk, so the long track is never held in memory.
@MainActor
private final class LoopingTrack {
    var envelope: SoundEnvelope?

    private let files: [AVAudioFile]
    private let players = [AVAudioPlayerNode(), AVAudioPlayerNode()]
    private let mixer = AVAudioMixerNode()
    private let filter: AVAudioUnitEQ?
    private let loopEnd: TimeInterval
    private let overlap: TimeInterval
    /// Where each player began in the recording, or nil if it is idle.
    private var offsets: [TimeInterval?] = [nil, nil]
    /// The last known place of each player, kept so a pause can carry on from there.
    private var positions: [TimeInterval] = [0, 0]
    private var lead = 0
    private var isFirstPass = true

    init?(name: String, type: String, loopEnd: TimeInterval, overlap: TimeInterval, isFiltered: Bool) {
        // Each player reads through its own file, because both read at once during the overlap.
        guard let url = Bundle.main.url(forResource: name, withExtension: type),
              let first = try? AVAudioFile(forReading: url), let second = try? AVAudioFile(forReading: url) else { return nil }
        files = [first, second]
        self.loopEnd = min(loopEnd, Double(first.length) / first.processingFormat.sampleRate)
        self.overlap = overlap
        filter = isFiltered ? AVAudioUnitEQ(numberOfBands: 1) : nil
        if let band = filter?.bands.first {
            band.filterType = .lowPass
            band.frequency = Float(BreathTone.open.cutoff)
            band.bypass = false
        }
    }

    func connect(to engine: AVAudioEngine) {
        let format = files[0].processingFormat
        engine.attach(mixer)
        for player in players {
            engine.attach(player)
            engine.connect(player, to: mixer, format: format)
        }
        if let filter {
            engine.attach(filter)
            engine.connect(mixer, to: filter, format: format)
            engine.connect(filter, to: engine.mainMixerNode, format: format)
        } else {
            engine.connect(mixer, to: engine.mainMixerNode, format: format)
        }
        mixer.outputVolume = 0
    }

    /// Starts from the beginning, or carries on from a pause. Does nothing if already playing.
    func play() {
        guard offsets[0] == nil, offsets[1] == nil else { return }
        schedule(lead, from: positions[lead])
    }

    func pause() {
        for index in players.indices {
            positions[index] = position(of: index)
            players[index].stop()
            offsets[index] = nil
        }
    }

    func stop() {
        for index in players.indices {
            players[index].stop()
            offsets[index] = nil
            positions[index] = 0
        }
        lead = 0
        isFirstPass = true
        mixer.outputVolume = 0
    }

    func update(level: Double, tone: BreathTone) {
        var time = position(of: lead)
        positions[lead] = time
        if time >= loopEnd - overlap {
            lead = 1 - lead
            isFirstPass = false
            schedule(lead, from: 0)
            time = 0
        }
        // Equal-power crossfade between the end of one pass and the start of the next.
        let progress = min(1, time / overlap) * .pi / 2
        players[lead].volume = isFirstPass ? 1 : Float(sin(progress))
        players[1 - lead].volume = isFirstPass ? 0 : Float(cos(progress))

        if let band = filter?.bands.first {
            band.frequency = Float(tone.cutoff)
            mixer.outputVolume = Float(level * tone.gain)
        } else {
            mixer.outputVolume = Float(level)
        }
    }

    private func schedule(_ index: Int, from start: TimeInterval) {
        let file = files[index], rate = file.processingFormat.sampleRate
        let first = AVAudioFramePosition(start * rate)
        let count = AVAudioFramePosition(loopEnd * rate) - first
        guard count > 0 else { return }
        players[index].stop()
        players[index].volume = isFirstPass ? 1 : 0
        players[index].scheduleSegment(file, startingFrame: first, frameCount: AVAudioFrameCount(count), at: nil)
        players[index].play()
        offsets[index] = start
        positions[index] = start
    }

    /// Seconds into the recording.
    private func position(of index: Int) -> TimeInterval {
        guard let offset = offsets[index], let node = players[index].lastRenderTime,
              let time = players[index].playerTime(forNodeTime: node) else { return positions[index] }
        return offset + max(0, Double(time.sampleTime) / time.sampleRate)
    }
}
