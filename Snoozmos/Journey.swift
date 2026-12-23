import Foundation

// Every duration in the night, in seconds. Pure functions of time, so any moment can be tested.

/// Smoothstep with clamped input. Every eased value in the journey uses this curve.
func ease(_ x: Double) -> Double {
    let x = min(1, max(0, x))
    return x * x * (3 - 2 * x)
}

enum Breath {
    /// Four seconds in, six seconds out, from 0 (empty) to 1 (full).
    static func level(at time: TimeInterval) -> Double {
        let phase = max(0, time).truncatingRemainder(dividingBy: 10)
        return phase < 4 ? ease(phase / 4) : 1 - ease((phase - 4) / 6)
    }
}

/// The flight from the title into the star field, measured from the tap.
enum Passage {
    static func depth(at t: TimeInterval, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : ease(t / 4.2)
    }

    static func titleFade(at t: TimeInterval, reduceMotion: Bool) -> Double {
        1 - ease(reduceMotion ? t / 0.32 : (t - 0.26) / 3.05)
    }

    static func thoughtAppears(_ index: Int, reduceMotion: Bool) -> TimeInterval {
        (reduceMotion ? 0.12 : 2.38) + Double(index) * 0.13
    }

    static func controlsAppear(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0.35 : 3.54 }
}

/// The descent into rest, measured from the moment the last trail has faded.
enum Journey {
    static let lastTrail: TimeInterval = 2.7
    static let countdownEnds: TimeInterval = 30
    static let fieldGone: TimeInterval = 39
    static let breathingBegins: TimeInterval = 48
    static let cuesEnd: TimeInterval = 68
    static let ends: TimeInterval = 163

    static func numeral(at t: TimeInterval) -> (value: Int, progress: Double)? {
        guard t >= 0, t < countdownEnds else { return nil }
        let pass = (t / 3).rounded(.down)
        return (10 - Int(pass), t / 3 - pass)
    }

    static func cue(at t: TimeInterval) -> (isInhale: Bool, progress: Double)? {
        guard t >= breathingBegins, t < cuesEnd else { return nil }
        let phase = (t - breathingBegins).truncatingRemainder(dividingBy: 10)
        return phase < 4 ? (true, phase / 4) : (false, (phase - 4) / 6)
    }

    /// 1 while the bed is lit, 0 at full black.
    static func light(at t: TimeInterval) -> Double { 1 - ease((t - 148) / 15) }
}

/// The quiet path for waking in the small hours, measured from releasing the hold.
enum Rescue {
    static let titleGone: TimeInterval = 10
    static let ends: TimeInterval = 90
    static let soundEnds: TimeInterval = 180
}

/// The return from black to the title.
enum Waking {
    static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 1.1 : 5.2 }
}
