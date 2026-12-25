import AVFAudio
import Observation
import QuartzCore

/// Plays one recording at a time, crossfading between them and always ending in silence.
@MainActor
@Observable
final class Soundscape {
    enum Purpose: Equatable {
        case landing, journey, preview, listening

        var fadeIn: TimeInterval {
            switch self {
            case .preview: 0.3
            case .journey: 2.7
            case .landing, .listening: 1.4
            }
        }

        /// Whether it goes on when the phone is locked.
        var playsInBackground: Bool { self == .journey || self == .listening }
    }

    static let journeyMinutes = 30.0
    /// Quiet from the first night. The Sounds room changes it, and the choice is remembered.
    static let defaultVolume = 0.25

    /// What plays now, or is about to.
    private(set) var current: (sound: Sound, purpose: Purpose)?
    private(set) var isEnabled: Bool
    private(set) var journeySound: Sound
    private(set) var volume: Double
    /// False if the last recording could not be played.
    private(set) var isWorking = true
    /// Called when a timed session of listening has faded to silence, or had to stop.
    @ObservationIgnored var onListeningEnded: () -> Void = {}

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let library = SoundLibrary()
    @ObservationIgnored private var voices: [Voice] = []
    /// Raised by every request, so that a recording that loads late never starts over a newer one.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var isInterrupted = false
    @ObservationIgnored private var master = 0.0
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: "soundEnabled") as? Bool ?? true
        volume = min(1, max(0, defaults.object(forKey: "soundVolume") as? Double ?? Self.defaultVolume))
        journeySound = defaults.string(forKey: "journeySound").flatMap(Sound.with) ?? .defaultJourney
        master = volume
        observeSystem()
    }

    // MARK: Choices

    func setEnabled(_ value: Bool) {
        isEnabled = value
        defaults.set(value, forKey: "soundEnabled")
        if !value { stop(over: 0.8) }
    }

    func setVolume(_ value: Double) {
        volume = min(1, max(0, value))
        defaults.set(volume, forKey: "soundVolume")
    }

    func chooseForJourney(_ sound: Sound) {
        journeySound = sound
        defaults.set(sound.id, forKey: "journeySound")
    }

    // MARK: Playback

    func playLanding() { play(.landing, for: .landing) }

    func playJourney() {
        // The recording of the moon may also be the one chosen for the journey. Then it simply goes on.
        if let current, current.purpose == .landing, current.sound == journeySound, let voice = voices.last, !voice.isRetired {
            self.current = (journeySound, .journey)
            return voice.goOn(for: .journey, minutes: Self.journeyMinutes)
        }
        play(journeySound, for: .journey, minutes: Self.journeyMinutes)
    }

    func play(_ sound: Sound, for purpose: Purpose, minutes: Double? = nil) {
        guard isEnabled else { return stop(over: 0.5) }
        if let current, current.sound == sound, current.purpose == purpose { return }
        current = (sound, purpose)
        isWorking = true
        revision += 1
        let request = revision
        Task {
            let recording = await library.recording(of: sound)
            guard request == revision else { return }
            guard let recording, startEngine(connecting: recording, for: purpose, minutes: minutes) else {
                isWorking = false
                stop(over: 0.5)
                if purpose == .listening { onListeningEnded() }
                return
            }
        }
    }

    func stop(over duration: TimeInterval = 2.5) {
        revision += 1
        current = nil
        let now = CACurrentMediaTime()
        for voice in voices { voice.retire(at: now, over: max(0.02, duration)) }
    }

    /// Leaves nothing playing out of sight except what was chosen for sleep.
    func enteredBackground() {
        guard let current, !current.purpose.playsInBackground else { return }
        stop(over: 0.4)
    }

    private func startEngine(connecting recording: Recording, for purpose: Purpose, minutes: Double?) -> Bool {
        isInterrupted = false // Whoever asks for sound now has already ended the call or the alarm.
        let now = CACurrentMediaTime()
        let voice = Voice(recording: recording, purpose: purpose,
                          envelope: .playing(from: now, fadeIn: purpose.fadeIn, minutes: minutes))
        engine.attach(voice.node)
        engine.connect(voice.node, to: engine.mainMixerNode, format: recording.loop.format)
        guard startEngineIfNeeded() else {
            engine.detach(voice.node)
            return false
        }
        for old in voices { old.retire(at: now, over: purpose.fadeIn) }
        voices.append(voice)
        voice.play()
        startClock()
        return true
    }

    private func startEngineIfNeeded() -> Bool {
        guard !engine.isRunning else { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            engine.mainMixerNode.outputVolume = Float(master)
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func startClock() {
        guard clock == nil else { return }
        lastTick = CACurrentMediaTime()
        let clock = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    private func tick() {
        let now = CACurrentMediaTime()
        master += (volume - master) * (1 - exp(-(now - lastTick) / 0.07))
        lastTick = now
        engine.mainMixerNode.outputVolume = Float(master)

        var finished: Voice?
        for voice in voices {
            voice.update(level: voice.envelope.level(at: now))
            guard now >= voice.envelope.endsAt else { continue }
            voice.stop()
            engine.detach(voice.node)
            finished = voice
        }
        guard let finished else { return }
        voices.removeAll { $0.envelope.endsAt <= now }
        guard voices.isEmpty else { return }
        // Only a timer runs out while its sound is still the current one.
        let ranOut = !finished.isRetired
        if ranOut { current = nil }
        if current == nil { shutDown() }
        if ranOut, finished.purpose == .listening { onListeningEnded() }
    }

    /// Everything off, with nothing left running to keep the app awake.
    private func shutDown() {
        clock?.invalidate()
        clock = nil
        for voice in voices {
            voice.stop()
            engine.detach(voice.node)
        }
        voices = []
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
            MainActor.assumeIsolated { self?.giveUp() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        })
    }

    private func interrupted(began: Bool, mayResume: Bool) {
        if began {
            isInterrupted = true
            clock?.invalidate()
            clock = nil
            for voice in voices { voice.pause() }
            engine.pause()
        } else if isInterrupted {
            isInterrupted = false
            if mayResume { restart() } else { giveUp() }
        }
    }

    /// The output changed, for example when headphones joined in. Carry on from the same place.
    private func restart() {
        guard !voices.isEmpty, !isInterrupted else { return }
        for voice in voices { voice.pause() }
        guard startEngineIfNeeded() else { return giveUp() }
        for voice in voices { voice.play() }
        startClock()
    }

    private func giveUp() {
        let wasListening = current?.purpose == .listening
        revision += 1
        current = nil
        shutDown()
        if wasListening { onListeningEnded() }
    }
}

/// A recording ready to loop without a seam: what is heard once, then what repeats.
private struct Recording: @unchecked Sendable {
    let intro: AVAudioPCMBuffer?
    let loop: AVAudioPCMBuffer

    init?(_ sound: Sound) {
        guard let url = Bundle.main.url(forResource: sound.file, withExtension: sound.type),
              let file = try? AVAudioFile(forReading: url),
              let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: whole)) != nil, whole.frameLength > 0 else { return nil }
        var content = 0..<Int(whole.frameLength)
        if sound.type == "mp3", let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let head = try? handle.read(upToCount: 4096), let padding = EncoderPadding(mp3: head) {
                content = padding.content(ofDecoded: content.count)
            }
        }
        let overlap = min(Int(sound.overlap * file.processingFormat.sampleRate), content.count / 3)
        guard overlap > 0 else {
            guard let loop = whole.part(content) else { return nil }
            self.loop = loop
            intro = nil
            return
        }
        // The end melts into the beginning, which is then skipped on every later pass.
        guard let loop = whole.part(content.lowerBound + overlap..<content.upperBound),
              let intro = whole.part(content.lowerBound..<content.lowerBound + overlap),
              let tail = loop.floatChannelData, let head = intro.floatChannelData else { return nil }
        let offset = Int(loop.frameLength) - overlap
        for channel in 0..<Int(loop.format.channelCount) {
            for frame in 0..<overlap {
                let angle = Float(frame) / Float(overlap) * .pi / 2
                tail[channel][offset + frame] = tail[channel][offset + frame] * cos(angle) + head[channel][frame] * sin(angle)
            }
        }
        self.loop = loop
        self.intro = intro
    }
}

private extension AVAudioPCMBuffer {
    func part(_ range: Range<Int>) -> AVAudioPCMBuffer? {
        guard !range.isEmpty, range.upperBound <= Int(frameLength), let source = floatChannelData,
              let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(range.count)),
              let target = copy.floatChannelData else { return nil }
        copy.frameLength = AVAudioFrameCount(range.count)
        for channel in 0..<Int(format.channelCount) {
            target[channel].update(from: source[channel] + range.lowerBound, count: range.count)
        }
        return copy
    }
}

/// Decodes recordings away from the main thread and remembers the last few.
private actor SoundLibrary {
    private var recent: [(id: String, recording: Recording)] = []

    func recording(of sound: Sound) -> Recording? {
        if let known = recent.first(where: { $0.id == sound.id }) { return known.recording }
        guard let recording = Recording(sound) else { return nil }
        recent.append((sound.id, recording))
        if recent.count > 3 { recent.removeFirst() }
        return recording
    }
}

/// One recording being played, with its own volume.
@MainActor
private final class Voice {
    let node = AVAudioPlayerNode()
    private(set) var purpose: Soundscape.Purpose
    private(set) var envelope: SoundEnvelope
    /// Fading because something else was asked for, not because its time is up.
    private(set) var isRetired = false

    private let recording: Recording
    /// Frames heard before the node last started, and since.
    private var heardBefore = 0
    private var heardSince = 0

    init(recording: Recording, purpose: Soundscape.Purpose, envelope: SoundEnvelope) {
        self.recording = recording
        self.purpose = purpose
        self.envelope = envelope
        node.volume = 0
    }

    /// Starts from the beginning, or carries on from a pause.
    func play() {
        let intro = Int(recording.intro?.frameLength ?? 0), loop = Int(recording.loop.frameLength)
        if heardBefore < intro {
            if let rest = recording.intro?.part(heardBefore..<intro) { node.scheduleBuffer(rest, at: nil, options: []) }
        } else {
            let place = (heardBefore - intro) % loop
            if place > 0, let rest = recording.loop.part(place..<loop) { node.scheduleBuffer(rest, at: nil, options: []) }
        }
        node.scheduleBuffer(recording.loop, at: nil, options: .loops)
        node.play()
    }

    func pause() {
        heardBefore += heardSince
        heardSince = 0
        node.stop()
    }

    func stop() { node.stop() }

    func retire(at time: TimeInterval, over duration: TimeInterval) {
        envelope = envelope.stopping(at: time, over: duration)
        isRetired = true
    }

    /// Keeps playing without a break, now with a timer.
    func goOn(for purpose: Soundscape.Purpose, minutes: Double) {
        self.purpose = purpose
        let end = SoundEnvelope.playing(from: CACurrentMediaTime(), fadeIn: 1, minutes: minutes)
        envelope.endsAt = end.endsAt
        envelope.fadeOut = end.fadeOut
    }

    func update(level: Double) {
        node.volume = Float(level)
        if let render = node.lastRenderTime, render.isSampleTimeValid, let time = node.playerTime(forNodeTime: render) {
            heardSince = max(0, Int(time.sampleTime))
        }
    }
}
