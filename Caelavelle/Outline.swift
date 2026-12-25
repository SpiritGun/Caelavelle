import Foundation

/// A drawing made of lines and curves, from the subset of SVG path syntax the artwork uses:
/// absolute M, L, H, V, Q, C and Z.
struct Outline {
    typealias Point = SIMD2<Double>
    private(set) var strokes: [[Point]] = []

    init(_ path: String) {
        var pen = Point.zero
        func draw(to point: Point) {
            strokes[strokes.count - 1].append(point)
            pen = point
        }
        func curve(_ point: (Double) -> Point) {
            for step in 1...20 { draw(to: point(Double(step) / 20)) }
        }

        let scanner = Scanner(string: path)
        scanner.charactersToBeSkipped = .whitespaces
        while let command = scanner.scanCharacter() {
            func number() -> Double { scanner.scanDouble() ?? 0 }
            func point() -> Point {
                let x = number()
                return Point(x, number())
            }
            switch command {
            case "M":
                pen = point()
                strokes.append([pen])
                // More points after a move are lines.
                while let x = scanner.scanDouble() { draw(to: Point(x, number())) }
            case "L": draw(to: point())
            case "H": draw(to: Point(number(), pen.y))
            case "V": draw(to: Point(pen.x, number()))
            case "Z": draw(to: strokes[strokes.count - 1][0])
            case "Q":
                let a = pen, b = point(), c = point()
                curve { t in
                    let s = 1 - t
                    let head: Point = a * (s * s) + b * (2 * s * t)
                    return head + c * (t * t)
                }
            case "C":
                let a = pen, b = point(), c = point(), d = point()
                curve { t in
                    let s = 1 - t
                    let head: Point = a * (s * s * s) + b * (3 * s * s * t)
                    let tail: Point = c * (3 * s * t * t) + d * (t * t * t)
                    return head + tail
                }
            default:
                assertionFailure("Unsupported path command \(command)")
            }
        }
    }
}

/// An outline measured on a grid of pixels.
struct OutlineRaster {
    let width: Int
    let height: Int
    /// Pixels from each pixel's middle to the nearest line. Large where nothing is near.
    private(set) var distance: [Float]
    /// Whether each pixel's middle is inside the shape, by the nonzero rule.
    private(set) var isInside: [Bool]

    /// The outline's origin lands in the middle of the grid. Distances are exact up to `reach` pixels.
    init(_ outline: Outline, width: Int, height: Int, scale: Double = 1, reach: Double) {
        self.width = width
        self.height = height
        distance = Array(repeating: .greatestFiniteMagnitude, count: width * height)
        isInside = Array(repeating: false, count: width * height)
        let middle = SIMD2(Double(width), Double(height)) / 2
        let strokes = outline.strokes.map { $0.map { $0 * scale + middle } }

        for stroke in strokes {
            for (a, b) in zip(stroke, stroke.dropFirst()) { measure(from: a, to: b, reach: reach) }
        }
        fill(strokes)
    }

    private mutating func measure(from a: SIMD2<Double>, to b: SIMD2<Double>, reach: Double) {
        let along = b - a
        let length = max((along * along).sum(), 1e-9)
        let left = max(0, Int(min(a.x, b.x) - reach)), right = min(width - 1, Int(max(a.x, b.x) + reach))
        let top = max(0, Int(min(a.y, b.y) - reach)), bottom = min(height - 1, Int(max(a.y, b.y) + reach))
        guard left <= right, top <= bottom else { return }
        for y in top...bottom {
            for x in left...right {
                let p = SIMD2(Double(x) + 0.5, Double(y) + 0.5) - a
                let t = min(1, max(0, (p * along).sum() / length))
                let away = p - along * t
                let d = Float((away * away).sum().squareRoot())
                if d < distance[y * width + x] { distance[y * width + x] = d }
            }
        }
    }

    private mutating func fill(_ strokes: [[SIMD2<Double>]]) {
        for y in 0..<height {
            let line = Double(y) + 0.5
            var crossings: [(x: Double, turn: Int)] = []
            for stroke in strokes {
                for index in stroke.indices {
                    let a = stroke[index], b = stroke[(index + 1) % stroke.count]
                    guard (a.y <= line) != (b.y <= line) else { continue }
                    crossings.append((a.x + (line - a.y) / (b.y - a.y) * (b.x - a.x), b.y > a.y ? 1 : -1))
                }
            }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            for (index, crossing) in crossings.enumerated() {
                winding += crossing.turn
                guard winding != 0, index + 1 < crossings.count else { continue }
                let first = max(0, Int((crossing.x - 0.5).rounded(.up)))
                let last = min(width - 1, Int((crossings[index + 1].x - 0.5).rounded(.up)) - 1)
                if first <= last { for x in first...last { isInside[y * width + x] = true } }
            }
        }
    }
}
