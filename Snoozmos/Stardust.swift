import Foundation

/// One quad on screen or in a baked picture. Matches `Sprite` in NightShaders.metal.
/// Coordinates are points with y pointing down.
struct Sprite: Equatable {
    var center: SIMD2<Float>
    var axisX: SIMD2<Float>
    var axisY: SIMD2<Float>
    var alpha: Float
    var unused: Float = 0
    var color: SIMD4<Float>
    /// Meaning depends on the ink that draws it.
    var shape: SIMD4<Float> = .zero
}

/// An opaque color from 0xRRGGBB.
func rgb(_ hex: UInt32) -> SIMD4<Float> {
    SIMD4(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255), 255) / 255
}

extension Sprite {
    /// An axis-aligned square whose edges are softened by half a pixel.
    static func speck(x: Double, y: Double, size: Double, alpha: Double, color: SIMD4<Float>) -> Sprite {
        let half = Float(size / 2), reach = half + 1
        return Sprite(center: [Float(x) + half, Float(y) + half], axisX: [reach, 0], axisY: [0, reach],
                      alpha: Float(alpha), color: color, shape: [half, reach, 0, 0])
    }

    /// A round dot.
    static func dot(x: Double, y: Double, radius: Double, alpha: Double, color: SIMD4<Float>) -> Sprite {
        let reach = Float(radius) + 1
        return Sprite(center: [Float(x), Float(y)], axisX: [reach, 0], axisY: [0, reach],
                      alpha: Float(alpha), color: color, shape: [Float(radius), reach, 0, 0])
    }

    /// A radial glow. `falloff` is two (distance, strength) stops between the bright center and nothing.
    static func glow(x: Double, y: Double, radius: Double, alpha: Double, color: SIMD4<Float>,
                     falloff: SIMD4<Float> = [0.22, 0.439, 0.61, 0.2195]) -> Sprite {
        Sprite(center: [Float(x), Float(y)], axisX: [Float(radius), 0], axisY: [0, Float(radius)],
               alpha: Float(alpha), color: color, shape: falloff)
    }

    /// A solid rectangle covering the whole view.
    static func cover(_ size: CGSize, color: SIMD4<Float>, alpha: Double) -> Sprite {
        let half = SIMD2(Float(size.width), Float(size.height)) / 2
        return Sprite(center: half, axisX: [half.x, 0], axisY: [0, half.y], alpha: Float(alpha), color: color)
    }
}

/// The random numbers of the prototype. The order in which they are drawn is part of each picture.
struct Seed {
    private var state: UInt32
    init(_ state: UInt32) { self.state = state }

    /// Uniform in 0..<1.
    mutating func next() -> Double {
        state = 1_664_525 &* state &+ 1_013_904_223
        return Double(state) / 4_294_967_296
    }
}

/// A transparent picture made of points around an origin, drawn once and then reused.
struct DustLayer {
    let size: CGSize
    /// Baked pixels per point.
    let density: Double
    private let origin: SIMD2<Double>
    private(set) var specks: [Sprite] = []
    /// Round strokes drawn over the points.
    private(set) var dots: [Sprite] = []
    /// As on an HTML canvas, an invalid opacity is ignored and the previous one stays.
    private var alpha = 1.0

    init(width: Double, height: Double, density: Double, origin: SIMD2<Double>? = nil, capacity: Int = 0) {
        size = CGSize(width: width, height: height)
        self.density = density
        self.origin = origin ?? SIMD2(width, height) / 2
        specks.reserveCapacity(capacity)
    }

    mutating func dot(_ x: Double, _ y: Double, _ color: SIMD4<Float>, _ opacity: Double, _ side: Double) {
        if opacity >= 0 { alpha = min(1, opacity) }
        specks.append(.speck(x: x + origin.x, y: y + origin.y, size: side, alpha: alpha, color: color))
    }

    mutating func stroke(_ outline: Outline, _ color: SIMD4<Float>, width: Double) {
        for stroke in outline.strokes {
            for (a, b) in zip(stroke, stroke.dropFirst()) {
                for step in 0..<4 {
                    let p = a + (b - a) * (Double(step) / 4) + origin
                    dots.append(.dot(x: p.x, y: p.y, radius: width / 2, alpha: 1, color: color))
                }
            }
        }
    }
}

/// The ring of stars, the bed, its quilt and the letter Z.
struct Stardust {
    /// A star of the ring that can come loose while the ring gathers or dissolves.
    struct Loose {
        let position: SIMD2<Double>
        let color: SIMD4<Float>
        let alpha: Double
        let size: Double
        let chance: Double
    }

    private(set) var clouds: [DustLayer] = []
    private(set) var loose: [[Loose]] = [[], []]
    private(set) var bed = DustLayer(width: 700, height: 390, density: 2, capacity: 40_000)
    private(set) var quilt = DustLayer(width: 480, height: 240, density: 3, capacity: 20_050)
    private(set) var zed = DustLayer(width: 64, height: 64, density: 3)

    private var seed = Seed(8276)
    private mutating func r() -> Double { seed.next() }

    /// Roughly normal around 0.
    private mutating func g() -> Double { r() + r() + r() + r() - 2 }

    // The order of the random draws below is part of the picture. Keep it.
    init() {
        clouds = [makeCloud(0), makeCloud(1)]
        makeBed()
        makeQuilt()
        makeZed()
    }

    private mutating func makeCloud(_ index: Int) -> DustLayer {
        let silver = rgb(0xdfdefc), cream = rgb(0xffebbc), violet = rgb(0xa9a5ff)
        let j = Double(index)
        var layer = DustLayer(width: 1120, height: 1120, density: 1.6, capacity: 17_000)
        for i in 0..<16_500 {
            let a = r() * 6.283
            var radius = 365 + 66 * cos(2 * a + 1.5 * j) + g() * (52 + 32 * sin(3 * a + j))
            if i % 5 == 0 { radius = 140 + 570 * r() }
            let x = radius * cos(a), y = radius * sin(a)
            let side = 0.42 + 1.64 * pow(r(), 6)
            let opacity = (0.18 + 0.67 * r()) * (0.75 + 0.24 * cos(a * 4 + j))
            let color = i % 6 == 0 ? cream : silver
            layer.dot(x, y, color, opacity, side)
            if i % 4 == 0 {
                loose[index].append(Loose(position: [x, y], color: color, alpha: opacity, size: side,
                                          chance: Double((i * 37) % 101) / 101))
            }
            if side > 1.8 { layer.dot(x - 1, y - 1, violet, 0.1, 4) }
        }
        return layer
    }

    private mutating func line(_ count: Int, _ color: SIMD4<Float>, width: Double = 2, opacity: Double = 0.55,
                               _ point: (Double, inout Stardust) -> (Double, Double)) {
        for _ in 0..<count {
            let along = r()
            let (x, y) = point(along, &self)
            let px = x + g() * width, py = y + g() * width
            let alpha = opacity * r() + 0.08
            bed.dot(px, py, color, alpha, 0.45 + 1.05 * r())
        }
    }

    private mutating func makeBed() {
        let gold = rgb(0xffd58a), ice = rgb(0xe2dcff), milk = rgb(0xfff6e4)
        for i in 0..<22_000 {
            let u = r(), v = r()
            let x = -213 + 423 * u + v * 43
            let y = 74 - 134 * v + 7 * sin(3 * u) + 8 * g()
            let alpha = 0.04 + 0.31 * r()
            bed.dot(x, y, i % 33 == 0 ? gold : ice, alpha, 0.45 + 0.84 * r())
        }
        for x in [-213.0, 210.0] {
            let h = x < 0 ? 193.0 : 158.0
            line(1900, gold, width: 3) { t, _ in (x - 9 * sin(t * 3.14), 106 - h * t) }
            line(850, gold) { t, _ in (x + 44 - 6 * sin(t * 3.14), -60 + (27 - h * 0.52) * t) }
            line(650, gold) { t, _ in (x + 44 * t, -h + 106 + (h * 0.48 - 139) * t - 10 * sin(t * 3.14)) }
            line(380, milk) { _, dust in
                let px = x + 4 * dust.g()
                return (px, 106 - h + 4 * dust.g())
            }
        }
        line(1750, gold, opacity: 0.38) { t, _ in (-213 + 423 * t, 74 + 7 * sin(t * 3.14)) }
        line(1100, ice, width: 4, opacity: 0.24) { t, _ in (-165 + 420 * t, -62 + 6 * sin(t * 3.14)) }
        for _ in 0..<2450 {
            let x = g() * 39, y = g() * 26
            let alpha = 0.16 + 0.38 * r()
            bed.dot(-146 + x - y * 0.39, -14 + y + x * 0.23, milk, alpha, 0.6 + r())
        }
        for j in 0..<4 {
            let j = Double(j)
            line(790, ice, width: 5, opacity: 0.24) { t, _ in
                (-100 + 48 * t + j * 72 + 11 * sin(t * 3 + j), 79 - t * 139)
            }
        }
        for _ in 0..<55 {
            let x = -183 + r() * 380
            bed.dot(x, -53 + r() * 124, gold, 0.92, 1.7)
        }
    }

    private mutating func makeQuilt() {
        func bump(_ x: Double, _ middle: Double, _ width: Double) -> Double {
            let d = (x - middle) / width
            return exp(-d * d)
        }
        func ridge(_ x: Double) -> Double {
            38 - 82 * bump(x, -49, 69) - 47 * bump(x, 47, 74) - 24 * bump(x, 119, 40)
        }
        let lavender = rgb(0xbfc5ff), pale = rgb(0xe4e0ff), hem = rgb(0xfff1d3), warm = rgb(0xffe6c5)
        for i in 0..<16_800 {
            let x = -113 + r() * 286, v = r()
            let top = ridge(x), y = top + (49 - top) * v
            let fold = cos(x * 0.103 + v * 3 + sin(x * 0.08) * 1.8)
            let px = x + g() * 2, py = y + g() * 2
            let shade = 0.14 + 0.15 * fold + 0.38 * pow(1 - v, 3)
            let alpha = shade * r()
            quilt.dot(px, py, i % 8 == 0 ? warm : lavender, alpha, 0.6 + r())
        }
        for _ in 0..<2400 {
            let x = r() * 276 - 108
            let y = ridge(x) + g() * 3
            let alpha = 0.1 + 0.66 * r()
            quilt.dot(x, y, pale, alpha, 0.55 + r())
        }
        for _ in 0..<850 {
            let v = r()
            let x = -90 + g() * 3 - 19 * v + 7 * sin(5 * v)
            quilt.dot(x, -23 + v * 67, hem, r() * 0.52, 1.1)
        }
    }

    private mutating func makeZed() {
        let gold = rgb(0xffdf9e)
        for _ in 0..<1050 {
            let a = r() * 3, u = a.truncatingRemainder(dividingBy: 1)
            let x = (a < 1 ? -15 + 30 * u : a < 2 ? 15 - 30 * u : -15 + 30 * u) + g() * 1.6
            let y = (a < 1 ? -17 : a < 2 ? -17 + 34 * u : 17) + g() * 1.6
            let alpha = r() * 0.9
            zed.dot(x, y, gold, alpha, 0.5 + r())
        }
    }
}
