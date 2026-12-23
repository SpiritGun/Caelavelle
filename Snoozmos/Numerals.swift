import Foundation

/// The countdown digits as single strokes, roughly 60 by 100 units around the origin.
enum Numerals {
    /// Half the side of the square that holds one digit and its glow.
    static let reach = 75.0

    private static let paths = [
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

    /// Straight segments (x0, y0, x1, y1) that follow each digit's stroke.
    static let segments: [[SIMD4<Float>]] = paths.map(flatten)

    /// Reads the subset of SVG path syntax used above: absolute M, L, H, V, Q, C and Z.
    static func flatten(_ path: String) -> [SIMD4<Float>] {
        typealias Point = SIMD2<Double>
        var segments: [SIMD4<Float>] = []
        var pen = Point.zero, start = Point.zero

        func draw(to end: Point) {
            segments.append(SIMD4(Float(pen.x), Float(pen.y), Float(end.x), Float(end.y)))
            pen = end
        }
        func curve(_ point: (Double) -> Point) {
            let steps = 16
            for step in 1...steps { draw(to: point(Double(step) / Double(steps))) }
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
                start = pen
            case "L": draw(to: point())
            case "H": draw(to: Point(number(), pen.y))
            case "V": draw(to: Point(pen.x, number()))
            case "Z": draw(to: start)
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
        return segments
    }
}
