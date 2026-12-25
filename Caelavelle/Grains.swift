import Foundation

/// One light in a swarm that the GPU moves by itself. Matches `Grain` in NightShaders.metal.
/// The meaning of each value is given where the swarm is made.
struct Grain: Equatable {
    var a = SIMD4<Float>.zero
    var b = SIMD4<Float>.zero
    var c = SIMD4<Float>.zero
    var d = SIMD4<Float>.zero
}

/// How a swarm moves at one moment. Matches `Motion` in NightShaders.metal.
/// Each swarm uses only what it needs.
struct Motion: Equatable {
    var middle = SIMD2<Float>.zero
    var stretch = SIMD2<Float>(1, 1)
    /// The wave that crosses the ring: its position, both widths, and 1 to gather or -1 to dissolve.
    var front: Float = 0
    var feather: Float = 1
    var tail: Float = 1
    var direction: Float = 1
    var turn: Float = 0
    var size: Float = 1
    var alpha: Float = 1
    var progress: Float = 0
    var time: Float = 0
    /// Which phrases the stars move between, and how far along they are.
    var morph: Float = 0
    var from: Float = 0
    var to: Float = 0
    var isStill: Float = 0
    var unused: Float = 0
}

/// The countdown numbers as clouds of points, 10 and 0 to 9.
enum NumberCloud {
    static let digits = [
        "M0 -48 C-38 -48 -38 48 0 48 C38 48 38 -48 0 -48Z M0 -3 V3",
        "M-25 -25 L0 -48 V47 M-28 47 H28",
        "M-28 -26 C-21 -62 33 -52 27 -17 Q26 -4 11 11 L-27 47 H29",
        "M-25 -46 H24 L-7 -6 C41 -13 37 50 -3 48 Q-20 48 -29 34",
        "M17 48 V-47 H11 L-32 18 H32",
        "M26 -46 H-21 L-25 -3 C23 -24 42 17 18 41 Q-4 58 -29 36",
        "M24 -42 C-15 -65 -38 0 -23 34 C-9 61 32 47 27 14 C22 -16 -17 -12 -27 10",
        "M-29 -46 H29 L-10 48",
        "M0 -3 C-37 -10 -31 -48 0 -48 C31 -48 37 -10 0 -3 C-41 6 -36 48 0 48 C36 48 41 6 0 -3Z",
        "M-24 42 C15 65 38 0 23 -34 C9 -61 -32 -47 -27 -14 C-22 16 17 12 27 -10"
    ]
    private static let ten = "M-74 -25 L-49 -48 V47 M-77 47 H-21 M49 -48 C11 -48 11 48 49 48 C87 48 87 -48 49 -48Z M49 -3 V3"

    /// a: x, y, depth, radius. b: tint, brightness, 1 for a wider light.
    static func grains(for number: Int) -> [Grain] {
        let width = number == 10 ? 416 : 240, height = 250
        let raster = OutlineRaster(Outline(number == 10 ? ten : digits[number]), width: width, height: height, scale: 2, reach: 10)
        var seed = Seed(UInt32((number + 1) * 19_493)), grains: [Grain] = []
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) {
                // An 8 point line at two pixels per point, counted from about a third coverage.
                guard raster.distance[y * width + x] < 8.18, seed.next() >= 0.1 else { continue }
                let tint = seed.next(), depth = (seed.next() - 0.5) * 0.13
                let px = Double(x - width / 2) / 2 + (seed.next() - 0.5) * 1.9
                let py = Double(y - height / 2) / 2 + (seed.next() - 0.5) * 1.9
                let radius = 0.23 + seed.next() * 0.64
                grains.append(Grain(a: SIMD4(Float(px), Float(py), Float(depth), Float(radius)),
                                    b: SIMD4(Float(tint), Float(seed.next()), 0, 0)))
            }
        }
        // Every 37th point has a wider, fainter light around it.
        return grains + stride(from: 0, to: grains.count, by: 37).map { index in
            var light = grains[index]
            light.b.z = 1
            return light
        }
    }
}

/// The stars of the ring that drift at the edge of the wave as it gathers or dissolves.
enum LooseCloud {
    /// a: x, y, brightness, size. b: chance. c: color.
    static func grains(_ stars: [Stardust.Loose]) -> [Grain] {
        stars.map { star in
            Grain(a: SIMD4(Float(star.position.x), Float(star.position.y), Float(star.alpha), Float(star.size)),
                  b: SIMD4(Float(star.chance), 0, 0, 0), c: star.color)
        }
    }
}

/// One constellation that takes the shape of three phrases in turn.
enum PhraseCloud {
    static let phrases = [["The night", "is here"], ["Away from", "the rush"], ["Rest", "gently"]]
    static let count = 6800
    /// Size of the lettering picture each phrase is sampled from.
    static let width = 1200, height = 290

    /// `coverage` holds one picture per phrase and `span` the width of the widest line, in pixels.
    ///
    /// a: first and second home. b: third home, radius, brightness. c: depth, first scatter x and y, lag.
    /// d: phase, color, lettering coverage.
    static func grains(coverage: [[UInt8]], span: Double) -> [Grain] {
        let homes = coverage.enumerated().map { spread(over: $1, seed: Seed(UInt32(8276 + $0 * 213))) }
        guard homes.count == 3 else { return [] }
        var seed = Seed(61_813)
        return (0..<count).map { index in
            let r = seed.next(), a = seed.next(), z = (seed.next() - 0.5) * 0.024
            let angle = seed.next() * .pi * 2, reach = 0.025 + 0.1 * seed.next().squareRoot(), lag = seed.next()
            let color: Float = r > 0.91 ? 0 : r > 0.72 ? 1 : r > 0.40 ? 2 : r > 0.25 ? 3 : r > 0.12 ? 4 : 5
            let radius = 0.35 + 0.85 * pow(seed.next(), 2)
            let phase = seed.next() * 1.6 - 0.8
            let first = homes[0][index] / Float(span), second = homes[1][index] / Float(span), third = homes[2][index] / Float(span)
            let solid = (homes[0][index].z + homes[1][index].z + homes[2][index].z) / 3
            return Grain(a: SIMD4(first.x, first.y, second.x, second.y),
                         b: SIMD4(third.x, third.y, Float(radius), Float(0.67 + 0.32 * a)),
                         c: SIMD4(Float(z), Float(cos(angle) * reach), Float(sin(angle) * reach), Float(lag)),
                         d: SIMD4(Float(phase), color, solid, 0))
        }
    }

    /// Spreads the stars evenly over the letters, sorted so that neighbors travel together.
    private static func spread(over coverage: [UInt8], seed: Seed) -> [SIMD3<Float>] {
        var seed = seed
        var eligible: [SIMD3<Float>] = []
        for y in 0..<height {
            for x in 0..<width where coverage[y * width + x] > 140 {
                eligible.append(SIMD3(Float(x - width / 2), Float(y - height / 2), Float(coverage[y * width + x]) / 255))
            }
        }
        guard !eligible.isEmpty else { return Array(repeating: .zero, count: count) }
        let homes = (0..<count).map { index in
            let pick = Int((Double(index) + seed.next()) * Double(eligible.count) / Double(count))
            var home = eligible[min(eligible.count - 1, pick)]
            home.x += Float((seed.next() - 0.5) * 0.7)
            home.y += Float((seed.next() - 0.5) * 0.7)
            return home
        }
        return homes.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    }
}

/// The finished sleeper taken apart into points, so it can gather out of the dark.
enum BodyCloud {
    static let limit = 6800

    /// Reads premultiplied BGRA pixels, one per point of the screen.
    ///
    /// a: x and y from the middle, drift, lift. b: brightness, radius, delay. c: color.
    static func grains(pixels: [UInt8], width: Int, height: Int) -> [Grain] {
        let step = max(1, min(3, min(width, height) / 330))
        var seed = Seed(61_813), grains: [Grain] = []
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                let px = min(width - 1, x + Int(seed.next() * Double(step)))
                let py = min(height - 1, y + Int(seed.next() * Double(step)))
                let index = (py * width + px) * 4
                let alpha = Double(pixels[index + 3]) / 255
                guard alpha >= 0.065 else { continue }
                let color = SIMD3(Double(pixels[index + 2]), Double(pixels[index + 1]), Double(pixels[index])) / 255 / alpha
                guard color.max() >= 0.392, seed.next() <= min(0.82, alpha * 0.94 + 0.12) else { continue }
                let radius = max(0.44, Double(step) * (0.32 + 0.42 * seed.next()))
                let delay = seed.next() * 0.14
                _ = seed.next()
                let drift = (seed.next() - 0.5) * 14, lift = 6 + seed.next() * 17
                grains.append(Grain(a: SIMD4(Float(px - width / 2), Float(py - height / 2), Float(drift), Float(lift)),
                                    b: SIMD4(Float(min(0.86, 0.32 + alpha * 0.7)), Float(radius), Float(delay), 0),
                                    c: SIMD4(Float(min(1, color.x)), Float(min(1, color.y)), Float(min(1, color.z)), 1)))
            }
        }
        guard grains.count > limit else { return grains }
        return (0..<limit).map { grains[$0 * grains.count / limit] }
    }
}

/// The letters of the title as points that travel into one circle.
enum TitleCloud {
    static let count = 4100

    /// `coverage` is a picture of the letters with one byte per pixel, for the whole screen.
    ///
    /// a: x and y from the middle as shares of the screen, angle, how far it turns on its way.
    /// b: distance from the circle, chance, phase, lag.
    static func grains(coverage: [UInt8], width: Int, height: Int) -> [Grain] {
        struct Point {
            var x, y, angle, scatter, chance, phase, lag: Double
        }
        var seed = Seed(7919), points: [Point] = []
        for y in 0..<height {
            for x in 0..<width where coverage[y * width + x] >= 95 {
                let u = Double(x) + 0.5 - Double(width) / 2, v = Double(y) + 0.5 - Double(height) / 2
                let wide = seed.next() + seed.next() + seed.next() - 1.5
                let scatter = wide * (seed.next() < 0.85 ? 0.055 : 0.24)
                let chance = seed.next(), phase = seed.next() * 6.283
                points.append(Point(x: u / Double(width), y: v / Double(height), angle: atan2(v, u),
                                    scatter: scatter, chance: chance, phase: phase, lag: seed.next()))
            }
        }
        points.sort { $0.angle < $1.angle }
        let n = min(points.count, count)
        return (0..<n).map { index in
            let p = points[index * points.count / n]
            let turn = (Double(index) / Double(n) - 0.5) * 2 * .pi - p.angle
            return Grain(a: SIMD4(Float(p.x), Float(p.y), Float(p.angle), Float(turn)),
                         b: SIMD4(Float(p.scatter), Float(p.chance), Float(p.phase), Float(p.lag)))
        }
    }
}
