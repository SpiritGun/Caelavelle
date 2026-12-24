import Foundation

/// One of the approved recordings.
struct Sound: Identifiable, Equatable {
    enum Group: String, CaseIterable, Identifiable {
        case music = "Dream music", noise = "Noise", beats = "Binaural"
        var id: String { rawValue }
    }

    let id: String
    let file: String
    var type = "mp3"
    let name: String
    let detail: String
    let group: Group
    let tint: UInt32
    /// Seconds at the start that are blended into the end to hide the loop.
    var overlap: TimeInterval = 0

    static let landing = all[0]
    static let defaultJourney = all[1]

    static func with(id: String) -> Sound? { all.first { $0.id == id } }

    static let all = [
        Sound(id: "veil", file: "Veil-of-Night", type: "wav", name: "Veil of Night", detail: "Our original entrance soundtrack",
              group: .music, tint: 0xdaa46e, overlap: 6),
        Sound(id: "safe", file: "Somewhere-Safe", name: "Somewhere Safe", detail: "Pink + gray · Delta 2 Hz", group: .music, tint: 0xdcbe8d),
        Sound(id: "star", file: "A-Star-Remembers", name: "A Star Remembers", detail: "Green + pink · Delta 2 Hz", group: .music, tint: 0xaeb6ef),
        Sound(id: "lullaby", file: "Last-Light-Lullaby", name: "Last Light Lullaby", detail: "Brown + black · Delta 2 Hz", group: .music, tint: 0xd09c82),
        Sound(id: "ocean", file: "Ocean-Beyond-Sleep", name: "Ocean Beyond Sleep", detail: "Brown + green + black · Delta 2 Hz", group: .music, tint: 0x8bc8c9),
        Sound(id: "white", file: "White-noise", name: "White noise", detail: "Even, soft static", group: .noise, tint: 0xe5e9f4),
        Sound(id: "pink", file: "Pink-noise", name: "Pink noise", detail: "Warm, rainfall-like hiss", group: .noise, tint: 0xe8a9c8),
        Sound(id: "brown", file: "Brown-noise", name: "Brown noise", detail: "Deep distant rumble", group: .noise, tint: 0xc58e64),
        Sound(id: "green", file: "Green-noise", name: "Green noise", detail: "Gentle mid-frequency rush", group: .noise, tint: 0x9acbab),
        Sound(id: "gray", file: "Gray-noise", name: "Gray noise", detail: "Perceptual EQ approximation", group: .noise, tint: 0xabb6ce),
        Sound(id: "blue", file: "Blue-noise", name: "Blue noise", detail: "Bright, airy hiss", group: .noise, tint: 0x81bbf4),
        Sound(id: "violet", file: "Violet-noise", name: "Violet noise", detail: "High-frequency hiss", group: .noise, tint: 0xbfa4ef),
        Sound(id: "black", file: "Black-noise", name: "Black noise", detail: "Very quiet, low rumble", group: .noise, tint: 0x7f809c),
        Sound(id: "delta", file: "Delta-2-Hz", name: "Delta · 2 Hz", detail: "Left 200 Hz · Right 202 Hz", group: .beats, tint: 0xbea7ed),
        Sound(id: "theta", file: "Theta-6-Hz", name: "Theta · 6 Hz", detail: "Left 200 Hz · Right 206 Hz", group: .beats, tint: 0x9bb3f0),
        Sound(id: "alpha", file: "Alpha-10-Hz", name: "Alpha · 10 Hz", detail: "Left 200 Hz · Right 210 Hz", group: .beats, tint: 0x8dcbb7),
        Sound(id: "beta", file: "Beta-20-Hz", name: "Beta · 20 Hz", detail: "Left 200 Hz · Right 220 Hz", group: .beats, tint: 0xe3bc86),
        Sound(id: "gamma", file: "Gamma-40-Hz", name: "Gamma · 40 Hz", detail: "Left 200 Hz · Right 240 Hz", group: .beats, tint: 0xe0a3b8)
    ]
}

/// One recording's volume from its first moment to silence. Without an end it plays on.
struct SoundEnvelope: Equatable {
    var startsAt: TimeInterval
    var from = 0.0
    var peak = 1.0
    var fadeIn: TimeInterval
    var endsAt = TimeInterval.infinity
    var fadeOut: TimeInterval = 12

    /// A recording that fades away at the end of a timer, over its last twelve seconds.
    static func playing(from now: TimeInterval, fadeIn: TimeInterval, minutes: Double?) -> SoundEnvelope {
        guard let minutes else { return SoundEnvelope(startsAt: now, fadeIn: fadeIn) }
        return SoundEnvelope(startsAt: now, fadeIn: fadeIn, endsAt: now + minutes * 60, fadeOut: min(12, minutes * 12))
    }

    func level(at time: TimeInterval) -> Double {
        let rise = min(1, max(0, (time - startsAt) / fadeIn))
        let fall = endsAt == .infinity ? 1 : min(1, max(0, (endsAt - time) / fadeOut))
        return (from + (peak - from) * rise) * fall
    }

    /// The same recording fading away from wherever it is now. An earlier end is kept.
    func stopping(at time: TimeInterval, over duration: TimeInterval) -> SoundEnvelope {
        guard endsAt > time + duration else { return self }
        let level = level(at: time)
        return SoundEnvelope(startsAt: time, from: level, peak: level, fadeIn: 1, endsAt: time + duration, fadeOut: duration)
    }
}

/// The silence an MP3 encoder adds around a recording. Removing it lets a loop join exactly.
struct EncoderPadding: Equatable {
    let start: Int
    let end: Int
    let total: Int

    /// Reads the LAME tag in the first frame of a file.
    init?(mp3 data: Data) {
        let bytes = [UInt8](data.prefix(4096))
        guard let tag = ["Xing", "Info"].lazy.compactMap({ Self.find(Array($0.utf8), in: bytes) }).first,
              tag + 144 < bytes.count, bytes[tag + 7] & 1 == 1 else { return nil }
        func number(at index: Int) -> Int { bytes[index..<index + 4].reduce(0) { $0 << 8 | Int($1) } }
        let flags = number(at: tag + 4)
        let fields = tag + 8 + (flags & 1 != 0 ? 4 : 0) + (flags & 2 != 0 ? 4 : 0) + (flags & 4 != 0 ? 100 : 0) + (flags & 8 != 0 ? 4 : 0)
        let delays = fields + 21
        guard delays + 2 < bytes.count else { return nil }
        start = Int(bytes[delays]) << 4 | Int(bytes[delays + 1]) >> 4
        end = (Int(bytes[delays + 1]) & 15) << 8 | Int(bytes[delays + 2])
        total = number(at: tag + 8) * 1152
    }

    private static func find(_ needle: [UInt8], in bytes: [UInt8]) -> Int? {
        (0..<max(0, bytes.count - needle.count)).first { bytes[$0..<$0 + needle.count].elementsEqual(needle) }
    }

    /// The part of `count` decoded frames that is the recording itself.
    func content(ofDecoded count: Int) -> Range<Int> {
        let length = total - start - end
        guard length > 0, count > length else { return 0..<count } // The decoder already removed it.
        let first = min(start + 529, count - length) // 529 frames is the delay of every MP3 decoder.
        return first..<first + length
    }
}
