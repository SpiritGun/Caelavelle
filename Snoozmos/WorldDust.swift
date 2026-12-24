import Foundation

/// The five drawn worlds, the sleeper they share and the lamp, all made of points.
struct WorldDust {
    private static let honey = rgb(0xffd282), snow = rgb(0xfff4d9), ice = rgb(0xbdcaff)
    private static let rose = rgb(0xffadbf), sea = rgb(0x76dce7), lilac = rgb(0xcf9eff)

    private(set) var layer = DustLayer(width: 560, height: 480, density: 2, capacity: 40_000)
    private var seed: Seed

    private init(seed: UInt32) { self.seed = Seed(78 + seed) }

    private mutating func r() -> Double { seed.next() }

    // MARK: Pictures

    static func scenery(of world: World) -> DustLayer? {
        guard world != .cozyBed else { return nil }
        var dust = WorldDust(seed: UInt32(world.rawValue))
        switch world {
        case .cozyBed: break
        case .moonCradle: dust.moon()
        case .cloudNine: dust.cloud()
        case .treeOfStillness: dust.tree()
        case .dreamBubble: dust.bubble()
        case .skyLantern: dust.lantern()
        }
        return dust.layer
    }

    static func sleeper() -> DustLayer {
        var dust = WorldDust(seed: 30)
        dust.path("M-141 27 Q-147 4 -118 9 Q-61 20 -48 52 Q-83 80 -141 27Z", snow, fill: 0.58, line: 0.75)
        dust.path("M-104 32 C-134 4 -110 -37 -79 -31 C-45 -27 -39 9 -58 30", honey, line: 0.76)
        dust.layer.stroke(Outline("M-85 -6 Q-76 3 -65 -7"), snow, width: 2.8)
        return dust.layer
    }

    static func blanket() -> DustLayer {
        var dust = WorldDust(seed: 31)
        dust.path("M-87 42 Q-47 -57 27 -14 C64 10 109 -3 146 44 Q56 78 -87 42Z", ice, fill: 0.65, line: 1.15)
        dust.path("M-59 47 Q-32 -12 10 -19 M-27 50 Q17 10 69 11 M44 52 Q92 19 118 23", snow, line: 0.65)
        return dust.layer
    }

    static func lamp() -> DustLayer {
        var layer = DustLayer(width: 104, height: 130, density: 3, origin: [52, 48])
        var seed = Seed(82_113)
        let gold = rgb(0xffcd80), milk = rgb(0xfff0ca), bronze = rgb(0xb17c50)
        func dot(_ x: Double, _ y: Double, _ color: SIMD4<Float>, _ alpha: Double, _ side: Double) {
            let px = x + (seed.next() - 0.5) * 2, py = y + (seed.next() - 0.5) * 2
            layer.dot(px, py, color, alpha, side)
        }
        func line(_ count: Int, _ color: SIMD4<Float>, weight: Double = 1, _ point: (Double) -> (Double, Double)) {
            for _ in 0..<count {
                let (x, y) = point(seed.next())
                let alpha = (0.36 + 0.6 * seed.next()) * weight
                dot(x, y, color, alpha, 0.48 + seed.next() * 0.62)
            }
        }
        for i in 0..<1450 {
            let v = seed.next(), u = seed.next()
            let alpha = 0.25 + 0.55 * seed.next()
            dot((u - 0.5) * 2 * (13 + v * 13), -22 + v * 24, i % 6 == 0 ? milk : gold, alpha, 0.38 + 0.84 * seed.next())
        }
        line(600, milk) { (-13 + 26 * $0, -22) }
        line(580, milk) { (-26 + 52 * $0, 2) }
        line(400, gold) { (0, 3 + 44 * $0) }
        line(430, bronze) { (-15 + 30 * $0, 48 + 2 * sin($0 * .pi)) }
        line(480, gold, weight: 0.65) { (-33 + 66 * $0, 55) }
        for x in [-26.0, 26] { line(210, bronze, weight: 0.55) { (x, 55 + 24 * $0) } }
        return layer
    }

    // MARK: Worlds

    private mutating func moon() {
        path("M-148 -145 C-216 35 -55 91 165 44 C55 217 -305 134 -148 -145Z", Self.honey, fill: 0.76, line: 1.6)
        path("M-153 -78 Q-158 -63 -151 -39 M106 76 Q55 108 -1 110", Self.snow, line: 0.6)
    }

    private mutating func cloud() {
        path("M-135 55 C-229 43 -246 126 -163 123 Q-126 170 -57 142 Q-3 184 76 145 C142 174 162 118 178 122 "
             + "C255 119 233 45 175 59 Q154 19 108 40 Q-39 24 -135 55Z", Self.ice, fill: 0.48, line: 1.15)
        path("M-170 96 Q-126 60 -92 102 M-59 127 Q-14 89 29 121 M53 97 Q107 54 151 94", Self.snow, line: 0.68)
    }

    private mutating func tree() {
        path("M-234 172 Q-201 43 -212 -51 Q-224 -99 -252 -126 M-209 11 Q-179 -80 -104 -104 "
             + "M-202 -35 Q-122 -152 5 -160 M-210 -21 Q-190 -143 -119 -189", Self.honey, line: 1.12)
        for i in 0..<9200 {
            let q = r() * 6.28, l = r().squareRoot()
            let x = -94 + 166 * l * cos(q), y = -143 + 64 * l * sin(q) + 15 * sin(5 * q)
            let side = r() * 2.1
            layer.dot(x, y, i % 4 == 0 ? Self.honey : Self.sea, r() * 0.67, side)
        }
        path("M-202 -46 Q-61 163 201 -22 Q-80 224 -202 -46Z", Self.honey, fill: 0.38)
        path("M201 -22 Q202 81 221 164 M196 1 Q234 -40 240 -96 M207 76 Q162 14 162 -74", Self.honey, line: 1.04)
        thread(2700, Self.sea, jitter: 6) { t, dust in
            let x = 200 + cos(t * 6.28) * dust.r() * 68
            return (x, -95 + sin(t * 6.28) * dust.r() * 65)
        }
    }

    private mutating func bubble() {
        for (j, color) in [Self.sea, Self.lilac, Self.ice].enumerated() {
            let radius = 189 - Double(j) * 3
            thread(4300, color, jitter: 3, bright: 0.69) { t, _ in (cos(t * 6.283) * radius, sin(t * 6.283) * radius) }
        }
        path("M-163 -49 Q-143 -136 -51 -162 Q-100 -136 -163 -49Z M106 134 Q149 114 164 63", Self.snow, fill: 0.63, line: 1.1)
        thread(5300, Self.ice, jitter: 5, bright: 0.33) { t, dust in
            let radius = 182 - pow(dust.r(), 3) * 47
            return (radius * cos(t * 6.28), radius * sin(t * 6.28))
        }
        path("M-142 38 Q0 101 145 40", Self.ice, line: 0.66)
    }

    private mutating func lantern() {
        path("M-74 -57 C-223 -254 222 -254 74 -57Z", Self.honey, fill: 0.41, line: 1.28)
        for isMirrored in [false, true] {
            path("M-37 -57 Q-112 -195 0 -196 M-73 -57 L-161 38 M-61 -57 L-125 51", Self.rose, line: 0.75, isMirrored: isMirrored)
        }
        path("M-171 28 Q0 85 171 28 L127 94 Q0 132 -127 94Z", Self.honey, fill: 0.35, line: 1.12)
        path("M-76 -64 H76 M-23 -62 Q0 -147 23 -62Z", Self.snow, fill: 0.74, line: 1)
    }

    // MARK: Brushes

    /// Scatters points along a shape's edge and, more sparsely, inside it.
    private mutating func path(_ path: String, _ color: SIMD4<Float>, fill: Double = 0, line: Double = 1, isMirrored: Bool = false) {
        let raster = OutlineRaster(Outline(path), width: 560, height: 480, reach: 2)
        for row in 0..<raster.height {
            for column in 0..<raster.width {
                let index = row * raster.width + column
                let isInside = fill > 0 && raster.isInside[index]
                // A 2.5 point line. Inside the shape its faint outermost pixels count as filling.
                let isEdge = raster.distance[index] < (isInside ? 1.43 : 1.74)
                guard isEdge || isInside else { continue }
                let amount = isEdge ? line * 1.45 : fill
                var left = amount
                while left > 0 {
                    if r() < left {
                        let side = 0.42 + pow(r(), 3) * 1.5
                        let spread = r() < 0.09 ? 15.0 : 3
                        let x = Double(column - 280) + (r() - 0.5) * spread
                        let y = Double(row - 240) + (r() - 0.5) * spread
                        let tint = r() < 0.12 ? Self.snow : color
                        layer.dot(isMirrored ? -x - side : x, y, tint, (isEdge ? 0.36 : 0.13) + r() * 0.55, side)
                    }
                    left -= 1
                }
            }
        }
    }

    private mutating func thread(_ count: Int, _ color: SIMD4<Float>, jitter: Double, bright: Double = 0.7,
                                 _ point: (Double, inout WorldDust) -> (Double, Double)) {
        for _ in 0..<count {
            let along = r()
            let (x, y) = point(along, &self)
            let px = x + jitter * (r() - 0.5), py = y + jitter * (r() - 0.5)
            let side = 0.6 + r() * 1.3
            layer.dot(px, py, color, (0.2 + 0.8 * r()) * bright, side)
        }
    }
}
