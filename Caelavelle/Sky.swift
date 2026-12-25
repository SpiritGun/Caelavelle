import Foundation

/// The faceless figure of white dust, the small stars around it, and the three tangled knots.
/// The order of the random draws is part of the picture. Keep it.
struct Presence {
    /// Calculated once, on whichever thread asks first.
    static let shared = Presence()

    /// a: x, y, brightness, size. b: phase, how far it strays.
    private(set) var grains: [Grain] = []
    /// Places as shares of the screen, with strength and phase.
    private(set) var stars: [(x: Double, y: Double, strength: Double, phase: Double)] = []
    private(set) var knots: [[KnotTurn]] = []

    private static let outline = "M0 19 C-10 19 -13 29 -13 37 Q-14 43 -10 46 Q-9 49 -6 51 C-7 56 -19 53 -23 60 "
        + "Q-26 65 -26 82 Q-26 88 -30 99 L-35 120 Q-37 127 -34 133 Q-32 136 -31 133 L-31 128 Q-29 131 -28 128 "
        + "L-28 122 Q-20 105 -19 95 L-16 83 Q-16 94 -20 109 C-24 128 -17 153 -14 175 L16 175 Q24 121 20 108 "
        + "Q16 94 17 81 Q19 88 19 94 Q19 101 28 119 L28 126 Q29 128 31 125 L31 131 Q32 134 34 131 "
        + "Q37 127 35 117 Q32 102 28 92 C26 82 28 65 22 58 Q19 55 9 54 Q4 53 8 49 Q14 44 13 35 C13 25 8 19 0 19Z"

    init() {
        let width = 600, height = 1600
        let raster = OutlineRaster(Outline(Self.outline), width: width, height: height, scale: 4, reach: 1)
        func isInside(_ x: Double, _ y: Double) -> Bool {
            raster.isInside[(Int((y * 4).rounded(.down)) + height / 2) * width + Int((x * 4).rounded(.down)) + width / 2]
        }
        var seed = Seed(5881)
        func noise() -> Double { seed.next() + seed.next() + seed.next() - 1.5 }

        for _ in 0..<68_000 {
            let x = seed.next() * 74 - 37, y = 18 + seed.next() * 156
            guard isInside(x, y) else { continue }
            let isEdge = !isInside(x - 1.6, y) || !isInside(x + 1.6, y) || !isInside(x, y - 1.5)
            let scatter = pow(seed.next(), 10) * (isEdge ? 17 : 7) + 0.41
            let power = (0.24 + 0.75 * seed.next()) * (isEdge ? 1.13 : 1) * (1 - ease((y - 55) / 15))
            let px = x + noise() * scatter, py = y + noise() * scatter
            let size = 0.14 + 0.32 * pow(seed.next(), 3), phase = seed.next() * 6.283
            // Below the shoulders the figure melts into the night.
            guard power > 0 else { continue }
            grains.append(Grain(a: SIMD4(Float(px), Float(py), Float(power), Float(size)),
                                b: SIMD4(Float(phase), Float(scatter), 0, 0)))
        }
        for _ in 0..<550 {
            let x = seed.next(), y = seed.next(), strength = seed.next()
            stars.append((x, y, strength, seed.next() * 6.28))
        }
        for _ in 0..<46 * 7 { _ = seed.next() } // lines the prototype prepares but never draws
        for count in [21, 19, 23] {
            knots.append((0...count).map { index in
                let angle = Double(index) * 2.41 + seed.next() * 1.5, radius = 0.45 + 0.75 * seed.next()
                let phase = seed.next() * 6.28, weight = 0.42 + 0.57 * seed.next()
                return KnotTurn(angle: angle, radius: radius, phase: phase, weight: weight, bend: seed.next() * 2 - 1)
            })
        }
    }
}

/// One turn of a tangled thread.
struct KnotTurn {
    let angle, radius, phase, weight, bend: Double

    /// One curve of the thread at one moment, in points from the middle of the knot.
    struct Curve {
        let from, controlA, controlB, to: SIMD2<Double>
        let opacity, width: Double
    }

    /// The thread of a thought. `slot` decides its pattern and keeps neighbors out of step.
    static func curves(slot: Int, at time: TimeInterval) -> [Curve] {
        let kind = slot % 3, turns = Presence.shared.knots[kind]
        let t = (time + Double(slot) * 0.471) * 0.46 + Double(kind) * 4
        let reach = [SIMD2(23.0, 16.0), SIMD2(20.0, 20.0), SIMD2(25.0, 15.0)][kind], scale = [0.30, 0.34, 0.28][kind]
        let tilt = [-0.27, 0.24, -0.08][kind] + 0.08 * sin(t), c = cos(tilt) * scale, s = sin(tilt) * scale
        func placed(_ p: SIMD2<Double>) -> SIMD2<Double> { SIMD2(p.x * c - p.y * s, p.x * s + p.y * c) }

        let points = turns.map { turn -> SIMD2<Double> in
            let angle = turn.angle + 0.31 * sin(t + turn.phase)
            let radius = turn.radius * (1 + 0.13 * cos(t * 1.2 + turn.phase))
            return SIMD2(cos(angle), sin(angle)) * reach * radius
        }
        return (1..<points.count).map { index in
            let a = points[index - 1], b = points[index], turn = turns[index]
            let k = 1.23 * turn.bend + 0.36 * cos(t + turn.phase)
            let controlA = SIMD2(a.x * 1.4 - a.y * k, a.y * 1.4 + a.x * k)
            let controlB = SIMD2(b.x * 1.45 + b.y * k, b.y * 1.45 - b.x * k)
            return Curve(from: placed(a), controlA: placed(controlA), controlB: placed(controlB), to: placed(b),
                         opacity: min(1, turn.weight * (0.83 + 0.13 * sin(t + turn.phase))),
                         width: (1.25 + 0.9 * turn.weight) * scale)
        }
    }
}

/// The three skies behind the figure, each painted once for the size of the screen.
/// The order of the random draws is part of each picture. Keep it.
struct SkyPainting {
    static let pictures: [Picture] = [.silverHalo, .milkyWay, .aurora]

    let size: CGSize
    /// Painted pixels per point.
    var density: Double { min(2, 1450 / Double(max(size.width, size.height))) }

    private var seed: Seed
    private let width, height, middle, unit, reach: Double

    private init(_ index: Int, size: CGSize) {
        self.size = size
        seed = Seed(UInt32(78 + index * 1203))
        width = Double(size.width)
        height = Double(size.height)
        let figure = ThoughtLayout.restingFigure(in: size)
        middle = figure.heart
        unit = figure.scale
        reach = min(width, height * 0.74)
    }

    static func strokes(for picture: Picture, size: CGSize) -> (density: Double, strokes: [Brushstroke]) {
        let index = pictures.firstIndex(of: picture) ?? 0
        var painting = SkyPainting(index, size: size)
        let ground = rgb([0x070b16, 0x090918, 0x050d18][index])
        var strokes = [Brushstroke(ink: .fill, sprites: [.cover(size, color: ground, alpha: 1)])]
        switch index {
        case 0: strokes += painting.silverHalo()
        case 1: strokes += painting.milkyWay()
        default: strokes += painting.aurora()
        }
        return (painting.density, strokes + [painting.farStars()])
    }

    private mutating func r() -> Double { seed.next() }
    private mutating func n() -> Double { seed.next() + seed.next() + seed.next() - 1.5 }

    private mutating func silverHalo() -> [Brushstroke] {
        let x = width / 2, y = middle - unit * 5, radius = unit * 31, cream = rgb(0xf9efdb)
        var specks: [Sprite] = []
        for _ in 0..<12_500 {
            let a = r() * 2 * .pi, stray = n()
            let distance = radius + stray * (1 + pow(r(), 3) * radius * 0.21)
            let alpha = (0.025 + 0.49 * pow(r(), 3)) * (0.5 - 0.5 * sin(a))
            specks.append(.speck(x: x + distance * cos(a), y: y + distance * sin(a), size: 0.35 + pow(r(), 5) * 1.6,
                                 alpha: alpha, color: cream))
        }
        let rings = (0..<3).map { index -> Sprite in
            let ring = radius * (1 + Double(index) * 0.038), outer = ring * 1.24
            // From 0.77 to 1.24 of the ring, brightest a little before the middle.
            return .glow(x: x, y: y, radius: outer, alpha: 0.32 * 0.196, color: rgb(0xeee3cf),
                         falloff: [Float(0.77 / 1.24), Float((0.77 + 0.49 * 0.47) / 1.24), 0, 0])
        }
        return [Brushstroke(ink: .brightBloom, sprites: [.glow(x: x, y: middle, radius: reach * 0.89, alpha: 0.31, color: rgb(0x85a1d2))]),
                Brushstroke(ink: .brightSpeck, sprites: specks), Brushstroke(ink: .brightRing, sprites: rings)]
    }

    private mutating func milkyWay() -> [Brushstroke] {
        let c = cos(-0.7), s = sin(-0.7), x = width / 2, y = middle - reach * 0.025, u = reach
        func placed(_ a: Double, _ b: Double) -> (x: Double, y: Double) { (x + a * c - b * s, y + a * s + b * c) }
        var clouds = [Sprite.glow(x: x, y: middle, radius: u * 0.9, alpha: 0.28, color: rgb(0x765d99))], specks: [Sprite] = []
        let blue = rgb(0x8094e1), rose = rgb(0xe3bbc1), white = rgb(0xe8e6ff), warm = rgb(0xfbe6ca)
        for index in 0..<1050 {
            let a = n() * u * 1.15, b = n() * u * 0.19 + sin(a / u * 9) * u * 0.055, p = placed(a, b)
            let radius = u * (0.018 + pow(r(), 3) * 0.22), alpha = 0.009 + r() * 0.027
            var cloud = Sprite.glow(x: p.x, y: p.y, radius: radius, alpha: alpha, color: index % 3 == 0 ? rose : blue)
            cloud.axisX = [Float(c * radius), Float(s * radius)]
            cloud.axisY = [Float(-s * radius * 0.68), Float(c * radius * 0.68)]
            clouds.append(cloud)
        }
        for index in 0..<32_000 {
            let a = n() * u * 1.4, stray = n()
            let b = stray * u * (0.05 + r() * 0.34) + sin(a / u * 9) * u * 0.055, p = placed(a, b)
            let alpha = 0.05 + 0.51 * pow(r(), 3)
            specks.append(.speck(x: p.x, y: p.y, size: 0.22 + 0.92 * pow(r(), 4), alpha: alpha, color: index % 4 == 0 ? warm : white))
        }
        return [Brushstroke(ink: .brightBloom, sprites: clouds), Brushstroke(ink: .brightSpeck, sprites: specks)]
    }

    private mutating func aurora() -> [Brushstroke] {
        let x = width / 2, u = reach, colors = [rgb(0x67dfc4), rgb(0x80aef1), rgb(0xb59ced)]
        var curtains: [Sprite] = []
        for index in 0..<3 {
            let j = Double(index)
            for k in 0..<1900 {
                let v = Double(k) / 1900, a = x + u * (v - 0.5) * 1.85
                let wave = 0.05 + 0.21 * cos(v * 6 + j * 0.6) + 0.068 * cos(v * 15 + j * 0.5) + 0.1 * j
                let length = u * (0.32 + 0.18 * sin(v * 9 + j) + 0.06 * r())
                let top = middle + u * wave - length, tall = length + 0.15 * u, half = u * 0.0015
                let alpha = (0.076 + 0.125 * r()) * (0.75 + 0.25 * cos(v * 34 + j))
                curtains.append(Sprite(center: [Float(a + half), Float(top + tall / 2)], axisX: [Float(half + 1), 0],
                                       axisY: [0, Float(tall / 2)], alpha: Float(alpha), color: colors[index],
                                       shape: [Float(half), Float(half + 1), 0, 0]))
            }
        }
        var horizon = Sprite.glow(x: x, y: middle + u * 0.3, radius: u * 0.85, alpha: 0.17, color: rgb(0xf3d0b9))
        horizon.axisY *= 0.13
        return [Brushstroke(ink: .brightBloom, sprites: [.glow(x: x, y: middle, radius: u, alpha: 0.23, color: rgb(0x4395ad))]),
                Brushstroke(ink: .brightCurtain, sprites: curtains), Brushstroke(ink: .brightBloom, sprites: [horizon])]
    }

    private mutating func farStars() -> Brushstroke {
        let white = rgb(0xf9f6ff)
        return Brushstroke(ink: .brightSpeck, sprites: (0..<1650).map { _ in
            let alpha = 0.05 + 0.45 * pow(r(), 3), size = 0.2 + pow(r(), 3) * 1.15
            let x = width * r()
            return .speck(x: x, y: height * r(), size: size, alpha: alpha, color: white)
        })
    }
}

/// The moon and the stars that stream past it.
enum Moon {
    /// Side of the square the artwork is drawn in, and the place of the diamond on screen.
    static func side(in size: CGSize) -> Double { min(Double(size.width) * 1.02, Double(size.height) * 0.82, 850) }

    static func diamond(in size: CGSize) -> CGPoint {
        let side = side(in: size)
        return CGPoint(x: Double(size.width) / 2 + side * 0.101, y: Double(size.height) / 2 - side * 0.156)
    }

    /// The area that answers to a touch, generous around the diamond.
    static func touchArea(in size: CGSize) -> CGRect {
        let reach = max(120, side(in: size) * 0.32), middle = diamond(in: size)
        return CGRect(x: Double(middle.x) - reach / 2, y: Double(middle.y) - reach / 2, width: reach, height: reach)
    }

    /// a: direction, phase, speed. b: exposure, brightness, width, 1 for a warm star.
    static func flight(in size: CGSize) -> [Grain] {
        var seed = Seed(6423)
        for _ in 0..<155 * 5 { _ = seed.next() }
        return (0..<min(4200, Int((1350 + Double(size.width * size.height) / 485).rounded()))).map { index in
            let angle = seed.next() * 2 * .pi, phase = seed.next(), speed = 0.095 + 0.115 * seed.next()
            let exposure = 0.022 + 0.12 * pow(seed.next(), 3), light = 0.14 + 0.86 * pow(seed.next(), 2)
            let weight: Float = seed.next() > 0.966 ? 1.55 : 1
            return Grain(a: SIMD4(Float(cos(angle)), Float(sin(angle)), Float(phase), Float(speed)),
                         b: SIMD4(Float(exposure), Float(light), weight, index % 7 == 0 ? 1 : 0))
        }
    }
}
