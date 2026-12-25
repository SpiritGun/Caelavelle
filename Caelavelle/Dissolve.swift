import Foundation

/// A released thought: a breath of light, a slow fall, and a glow where the night takes it in.
/// Measured from the tap.
struct Fall: Equatable {
    let delay: TimeInterval
    let duration: TimeInterval
    let afterglow: TimeInterval

    /// Neighbors fall at slightly different speeds.
    init(serial: Int, reduceMotion: Bool) {
        delay = reduceMotion ? 0 : 0.26
        duration = reduceMotion ? 1.15 : 5 + Double(serial % 5) * 0.17
        afterglow = reduceMotion ? 0.7 : 2.4
    }

    var ends: TimeInterval { delay + duration + afterglow }
}

/// The empty sky turns into the countdown: the strands of light draw the orb to the middle,
/// where it dissolves into the stars of the 10. Measured in seconds of the full-length version.
enum Dissolve {
    /// The empty sky rests at least this long, and until every falling star has gone.
    static func quiet(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0.65 : 2.8 }
    static func pace(reduceMotion: Bool) -> Double { reduceMotion ? 1.7 : 1 }

    static let ends: TimeInterval = 6.8
    /// The orb leaves its place, and the lights of saved thoughts begin to fade.
    static let lifts: TimeInterval = 1.5
    /// The 10 is already on its way when its stars have gathered.
    static let handoff: TimeInterval = 0.18 * Journey.numeralTravels

    /// The words above the orb. One line has gone before the next appears, and both are gone before the orb rises.
    /// `quiet` counts from the last thought, `age` is negative until the dissolve begins.
    static func caption(quiet: TimeInterval, age: TimeInterval) -> (text: String, opacity: Double) {
        guard age >= 0 else {
            return ("Your mind is empty now…", ease((quiet - 0.2) / 0.7) * (1 - ease((age + 0.45) / 0.4)))
        }
        return ("Journeying into sleep…", ease(age / 0.35) * (1 - ease((age - 0.85) / 0.65)))
    }
    static func savedLightOpacity(at age: TimeInterval) -> Double { 1 - min(1, max(0, (age - lifts) / 3.1)) }

    /// Progress of the 10 towards the viewer. Negative at first, so that it never changes speed.
    static func numeralProgress(at age: TimeInterval) -> Double {
        (age - ends + handoff) / Journey.numeralTravels
    }
}

/// The glowing orb that sends a thought into the sky.
enum Orb {
    static let radius = 23.0

    /// How brightly it glows, from 0 to 1, in a slow rhythm of its own.
    static func glow(at time: TimeInterval, reduceMotion: Bool) -> Double {
        reduceMotion ? 0.5 : 0.5 - 0.5 * cos(time / 7.6 * 2 * .pi)
    }

    struct Place: Equatable {
        var center: CGPoint
        var scale = 1.0
        var opacity = 1.0
    }

    /// Where the orb is, given its place in the controls and, once the sky is empty, the age of the dissolve.
    static func place(home: CGPoint, glow: Double, dissolve age: TimeInterval?, in size: CGSize, reduceMotion: Bool) -> Place {
        let age = age ?? 0
        let bob = reduceMotion ? 0 : (2 - 7 * glow) * (1 - ease(age / Dissolve.lifts))
        let pull = ease((age - Dissolve.lifts) / 3.5)
        return Place(
            center: CGPoint(x: Double(home.x) + (Double(size.width) / 2 - Double(home.x)) * pull,
                            y: Double(home.y) + bob + (Double(size.height) / 2 - Double(home.y)) * pull),
            scale: 1 - 0.47 * ease((age - 3.25) / 2.5),
            opacity: (0.78 + 0.22 * glow) * (1 - ease((age - 2.85) / 1.8)))
    }
}
