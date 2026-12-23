import Foundation

/// How long the music plays before it fades into silence.
enum SoundTimer: Int, CaseIterable, Identifiable {
    case off = 0, tenMinutes = 10, halfHour = 30, hour = 60

    var id: Int { rawValue }
    var duration: TimeInterval { TimeInterval(rawValue * 60) }

    var title: String {
        switch self {
        case .off: "Sound off"
        case .tenMinutes: "Low Tide Satellites · 10 min"
        case .halfHour: "Low Tide Satellites · 30 min"
        case .hour: "Low Tide Satellites · 1 hour"
        }
    }
}

/// One track's volume from its first moment to silence.
struct SoundEnvelope: Equatable {
    var startsAt: TimeInterval
    var from = 0.0
    var peak = 0.65
    var fadeIn: TimeInterval = 2.6
    var endsAt: TimeInterval
    var fadeOut: TimeInterval = 10

    func level(at time: TimeInterval) -> Double {
        let rise = min(1, max(0, (time - startsAt) / fadeIn))
        let fall = min(1, max(0, (endsAt - time) / fadeOut))
        return (from + (peak - from) * rise) * fall
    }

    /// The same track fading away from wherever it is now.
    func stopping(at time: TimeInterval, over duration: TimeInterval = 2.5) -> SoundEnvelope {
        let level = level(at: time)
        return SoundEnvelope(startsAt: time, from: level, peak: level, endsAt: time + duration, fadeOut: duration)
    }
}

/// The shared breath, heard as a slow opening and closing of the music.
struct BreathTone: Equatable {
    var gain: Double
    var cutoff: Double

    static let open = BreathTone(gain: 0.75, cutoff: 1550)

    static func journey(at t: TimeInterval) -> BreathTone {
        let time = t - Journey.breathingBegins
        return tone(time: time, mix: ease((time + 3) / 3) * (1 - ease((time - 96) / 8)))
    }

    static func rescue(at t: TimeInterval) -> BreathTone {
        let time = t - 30
        return tone(time: time, mix: ease((time + 6) / 6) * (1 - ease((time - 30) / 30)))
    }

    private static func tone(time: TimeInterval, mix: Double) -> BreathTone {
        let b = Breath.level(at: time)
        let rest = ease((time - 100) / 15)
        return BreathTone(gain: 0.75 + mix * (0.5 * b - 0.25) - 0.15 * rest,
                          cutoff: 1550 * pow((390 + 1460 * b * b) / 1550, mix) * (1 - 0.47 * rest))
    }
}
