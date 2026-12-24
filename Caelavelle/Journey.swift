import Foundation

// Every duration in the night, in seconds. Pure functions of time, so any moment can be tested.

/// Smoothstep with clamped input. Every eased value in the journey uses this curve.
func ease(_ x: Double) -> Double {
    let x = min(1, max(0, x))
    return x * x * (3 - 2 * x)
}

/// The breath of the sleeper, the lamp and the lights, measured from the finished world.
enum Breath {
    static let inhale: TimeInterval = 6
    static let exhale: TimeInterval = 8
    static let pause: TimeInterval = 4
    /// Two guided breaths with a pause between them.
    static let guided = 2 * (inhale + exhale) + pause

    struct Cue: Equatable {
        let isInhale: Bool
        let progress: Double
    }

    /// Fullness from 0 to 1, with the word to show while breathing is guided.
    static func state(at time: TimeInterval) -> (level: Double, cue: Cue?) {
        let time = max(0, time), cycle = inhale + exhale
        if time >= cycle, time < cycle + pause { return (0, nil) }
        let isGuided = time < guided
        var phase = time
        if !isGuided {
            phase = (time - guided).truncatingRemainder(dividingBy: cycle)
        } else if time >= cycle + pause {
            phase = time - cycle - pause
        }
        if phase < inhale {
            return (ease(phase / inhale), isGuided ? Cue(isInhale: true, progress: phase / inhale) : nil)
        }
        let out = (phase - inhale) / exhale
        return (1 - ease(out), isGuided ? Cue(isInhale: false, progress: out) : nil)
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

/// How a dream world gathers: first the ring of stars, then the sleeper.
enum Formation {
    static let ring: TimeInterval = 6.5
    static let body: TimeInterval = 6.5
    static let total = ring + body

    /// `ring` is eased, `body` is linear because each of its points eases on its own.
    static func progress(at t: TimeInterval, start: TimeInterval) -> (ring: Double, body: Double) {
        (ease((t - start) / ring), min(1, max(0, (t - start - ring) / body)))
    }
}

/// The descent into rest, measured from the moment the last trail has faded.
enum Journey {
    static let lastTrail: TimeInterval = 2.7
    /// Each number comes closer for four seconds, then leaves half a second of quiet.
    static let numeralTravels: TimeInterval = 4
    static let numeralPause: TimeInterval = 0.5
    static let countdownEnds = 10 * (numeralTravels + numeralPause)
    static let fieldGone = countdownEnds + 9
    static let wordsBegin = countdownEnds + 4
    static let arrival = wordsBegin + 36
    static let ready = arrival + Formation.total

    /// The number on its way, or nil in the pauses and outside the countdown.
    static func numeral(at t: TimeInterval) -> (value: Int, progress: Double)? {
        guard t >= 0, t < countdownEnds else { return nil }
        let pass = (t / (numeralTravels + numeralPause)).rounded(.down)
        let progress = (t - pass * (numeralTravels + numeralPause)) / numeralTravels
        return progress < 1 ? (10 - Int(pass), progress) : nil
    }

    /// Size of a number, as a share of the screen. It approaches at the speed of the phrases, which
    /// cross their whole distance in `Affirmation.flight` seconds, and is gone before it gets too close.
    static func numeralScale(at progress: Double) -> Double {
        let start = 0.18
        return 0.24 * start / (start - progress * numeralTravels / Affirmation.flight)
    }
}

/// Three phrases made of one constellation, measured from its first light.
enum Affirmation {
    /// How long the stars take to reach the viewer. The same number is in `phraseStar` in NightShaders.metal.
    static let flight: TimeInterval = 34.5

    /// Which phrases are visible, and how far the stars have moved from one to the other.
    static func phase(at t: TimeInterval) -> (from: Int, to: Int, morph: Double) {
        if t < 5.8 { return (0, 0, 0) }
        if t < 10.2 { return (0, 1, ease((t - 5.8) / 4.4)) }
        if t < 14.2 { return (1, 1, 0) }
        if t < 19 { return (1, 2, ease((t - 14.2) / 4.8)) }
        return (2, 2, 0)
    }
}

/// The quiet path for waking in the small hours, measured from releasing the hold.
enum Rescue {
    static let titleGone: TimeInterval = 10
    static let arrival: TimeInterval = 17
    static let ready = arrival + Formation.total
}

/// Letting go of the world in two gentle steps.
struct Farewell: Equatable {
    enum Stage { case resting, awaitingFirst, releasing, awaitingLast, fading }

    /// Quiet rest after the guided breaths, before the first prompt.
    static let begins = Breath.guided + 12
    static let ringRelease: TimeInterval = 8
    static let bodyRelease: TimeInterval = 3.65
    static let releaseEnds = ringRelease + bodyRelease + 0.5
    static let fadeEnds: TimeInterval = 4.5
    static let soundFade: TimeInterval = 4.3
    /// Time for the words to appear and one slow breath out. Then the light follows by itself.
    static let breath = 2 + Breath.exhale

    var stage = Stage.resting
    var since: TimeInterval = 0

    var isWaiting: Bool { stage == .awaitingFirst || stage == .awaitingLast }

    struct Visibility: Equatable {
        var body = 1.0, lamp = 1.0
        /// How much of the ring has gone, and how far the sleeper has drifted away.
        var ringRelease = 0.0, bodyRelease = 0.0
    }

    func visibility(at now: TimeInterval) -> Visibility {
        let t = max(0, now - since)
        switch stage {
        case .resting, .awaitingFirst:
            return Visibility()
        case .releasing:
            let gone = ease((t - Self.ringRelease) / Self.bodyRelease)
            return Visibility(body: 1 - gone, ringRelease: ease(t / Self.ringRelease), bodyRelease: gone)
        case .awaitingLast:
            return Visibility(body: 0, ringRelease: 1, bodyRelease: 1)
        case .fading:
            return Visibility(body: 0, lamp: 1 - ease(t / 3.6), ringRelease: 1, bodyRelease: 1)
        }
    }
}

/// The return from black to the title.
enum Waking {
    static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 1.1 : 5.2 }
}
