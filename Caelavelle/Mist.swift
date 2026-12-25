import Foundation

/// The smoothest of the curves, with no jolt at either end. Used where one scene covers another.
func glide(_ x: Double) -> Double {
    let x = min(1, max(0, x))
    return x * x * x * (10 + x * (-15 + 6 * x))
}

/// The way in from the moon, behind a veil of matte violet. Measured from the touch, for both paths.
enum Crossing {
    static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 1.4 : 5.4 }
    /// When the violet hides everything and the next scene takes its place.
    static func swap(reduceMotion: Bool) -> TimeInterval { 0.44 * duration(reduceMotion: reduceMotion) }

    /// How far the moon has sunk into the violet.
    static func cover(at t: TimeInterval, reduceMotion: Bool) -> Double {
        glide(t / swap(reduceMotion: reduceMotion))
    }

    /// How far the next scene has come out of it.
    static func reveal(at t: TimeInterval, reduceMotion: Bool) -> Double {
        let swap = swap(reduceMotion: reduceMotion)
        return glide((t - swap) / (duration(reduceMotion: reduceMotion) - swap))
    }
}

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

/// The figure drifts apart once the sky is empty, while the sky itself stays alive.
enum Dissolve {
    /// The empty sky rests at least this long, and until every falling light has gone.
    static func quiet(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0.65 : 2.8 }
    static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 2.5 : 9 }
    /// The mist begins to rise while the figure is still dissolving.
    static func mistRises(reduceMotion: Bool) -> TimeInterval { 0.52 * duration(reduceMotion: reduceMotion) }

    static func captionOpacity(at age: TimeInterval) -> Double { 1 - ease(age) }
    static func savedLightOpacity(at age: TimeInterval) -> Double { 1 - ease(age / 1.6) }
}

/// Violet-white mist that hides the change from the sky to the title.
enum Mist {
    static func rise(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 1.4 : 4.4 }
    private static func hold(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0.35 : 0.7 }
    private static func fall(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 1.8 : 5.2 }

    static func up(at age: TimeInterval, reduceMotion: Bool) -> Double { ease(age / rise(reduceMotion: reduceMotion)) }

    static func down(at age: TimeInterval, reduceMotion: Bool) -> Double {
        ease((age - rise(reduceMotion: reduceMotion) - hold(reduceMotion: reduceMotion)) / fall(reduceMotion: reduceMotion))
    }

    /// Layered noise that repeats seamlessly, as one value from 0 to 1 per point.
    /// `cloudAt` in NightShaders.metal turns it back into its range of -1.3 to 1.3.
    static func clouds() -> [Float] {
        let n = 256
        var seed = Seed(394_781), sum = [Double](repeating: 0, count: n * n)
        for step in [64, 32, 16, 8, 4, 2] {
            let m = n / step, grid = (0..<m * m).map { _ in seed.next() }
            let strength = pow(Double(step) / 64, 0.68)
            for y in 0..<n {
                let j = y / step, v = ease(Double(y % step) / Double(step)), a = j * m, b = (j + 1) % m * m
                for x in 0..<n {
                    let i = x / step, k = (i + 1) % m, u = ease(Double(x % step) / Double(step))
                    let top = grid[a + i] * (1 - u) + grid[a + k] * u
                    let bottom = grid[b + i] * (1 - u) + grid[b + k] * u
                    sum[y * n + x] += strength * (top + (bottom - top) * v - 0.5)
                }
            }
        }
        return sum.map { Float(min(1, max(0, $0 / 2.6 + 0.5))) }
    }
}

/// "Falling into Sleep", dark against a slowly moving light. The letters then come apart into one
/// breathing circle, and the 10 sets out from it. Measured from the moment the mist is complete.
enum Title {
    /// The light is already moving when the letters begin their own clock.
    static func delay(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0.8 : 4.3 }
    static func launch(reduceMotion: Bool) -> TimeInterval { delay(reduceMotion: reduceMotion) + 24 }
    /// The last of the darkness behind the letters has lifted.
    static func ends(reduceMotion: Bool) -> TimeInterval { delay(reduceMotion: reduceMotion) + 31.5 }

    /// Everything about the light and the letters at one moment.
    struct Look: Equatable {
        var light = 0.0
        /// Softness of the light in points.
        var blur = 0.0
        var scale = 1.0
        /// Darkness over the light, and the warm letters above it.
        var dark = 0.0
        var ink = 0.0
    }

    static func look(at t: TimeInterval, reduceMotion: Bool) -> Look {
        let age = max(0, t - delay(reduceMotion: reduceMotion))
        return Look(light: ease(t / (reduceMotion ? 1.6 : 4.5)) * (1 - ease(age - 12.5)),
                    blur: 9 * (1 - ease(t / (reduceMotion ? 1.9 : 5.35))),
                    scale: reduceMotion ? 1 : 1 + 0.028 * ease(age / 12.5),
                    dark: ease((age - 6.7) / 5.8) * (1 - ease((age - 24.5) / 7)),
                    ink: 0.76 * ease((age - 7.65) / 4.65) * (1 - ease((age - 13.1) / 2.5)))
    }
}
