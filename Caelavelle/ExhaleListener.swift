import AVFAudio
import Observation

/// Listens for a breath out while the night waits for one, if the viewer has allowed it.
/// It measures loudness and nothing else: no sound is recorded, stored or sent anywhere.
@MainActor
@Observable
final class ExhaleListener {
    private(set) var isListening = false
    @ObservationIgnored var onExhale: () -> Void = {}
    /// Told before the audio session changes, so the music can make room.
    @ObservationIgnored var onChange: (Bool) -> Void = { _ in }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var detector = BreathDetector()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let names = [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type != AVAudioSession.InterruptionType.ended.rawValue else { return }
                MainActor.assumeIsolated { self?.stop() }
            }
        }
    }

    /// True until the viewer has answered the system's question, which it asks only once.
    static var needsPermission: Bool { AVAudioApplication.shared.recordPermission == .undetermined }

    static func askPermission() async { _ = await AVAudioApplication.requestRecordPermission() }

    /// The next breath must begin from quiet.
    func startOver() { detector.startOver() }

    /// Does nothing without permission. A tap always takes the place of a breath.
    func start() {
        guard !isListening, AVAudioApplication.shared.recordPermission == .granted else { return }
        if open() { isListening = true } else { close() }
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        close()
    }

    private func open() -> Bool {
        let session = AVAudioSession.sharedInstance()
        onChange(true)
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            return false
        }
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        detector = BreathDetector()
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format,
                                    block: Self.meter(sampleRate: format.sampleRate) { [weak self] loudness, duration in
            self?.hear(loudness, for: duration)
        })
        do { try engine.start() } catch {
            engine.inputNode.removeTap(onBus: 0)
            return false
        }
        self.engine = engine
        return true
    }

    private func close() {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        onChange(false)
    }

    private func hear(_ loudness: Double, for duration: TimeInterval) {
        if isListening, detector.hear(loudness, for: duration) { onExhale() }
    }

    /// Runs on the audio thread, so it is kept apart from everything on the main one.
    nonisolated private static func meter(sampleRate: Double, report: @escaping @MainActor (Double, TimeInterval) -> Void)
        -> AVAudioNodeTapBlock {
        let filter = Filter(sampleRate: sampleRate)
        return { buffer, _ in
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            // Short slices, because the system may deliver a tenth of a second or more at a time.
            let count = Int(buffer.frameLength), slice = 1024
            var values: [(Double, TimeInterval)] = []
            for start in stride(from: 0, to: count, by: slice) {
                let length = min(slice, count - start)
                let loudness = filter.band.loudness(of: UnsafeBufferPointer(start: samples + start, count: length))
                values.append((loudness, Double(length) / sampleRate))
            }
            let heard = values
            DispatchQueue.main.async {
                MainActor.assumeIsolated { for value in heard { report(value.0, value.1) } }
            }
        }
    }
}

/// The filter remembers its last samples. Only the audio thread ever touches it.
private final class Filter: @unchecked Sendable {
    var band: BreathBand

    init(sampleRate: Double) { band = BreathBand(sampleRate: sampleRate) }
}
