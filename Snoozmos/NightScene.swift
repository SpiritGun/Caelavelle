import Foundation

/// A picture prepared once and drawn many times.
enum Picture: Hashable, CaseIterable {
    case cloudA, cloudB, bed, quilt, zed, inhale, exhale
}

/// How a group of sprites is painted.
enum Ink: Hashable {
    case fill, speck, dot, glow
    /// Like `dot` and `glow`, but adding light.
    case brightDot, brightGlow
    case numeral
    case picture(Picture)
}

struct Brushstroke {
    let ink: Ink
    let sprites: [Sprite]
}

/// Composes everything in front of the title and the star field, back to front.
/// Only arithmetic: it turns a moment into sprites and knows nothing about Metal.
struct NightScene {
    let size: CGSize
    let reduceMotion: Bool
    /// Cue artwork size in the prototype's pixels, by picture.
    let cueSizes: [Picture: CGSize]

    private var width: Double { Double(size.width) }
    private var height: Double { Double(size.height) }
    private var short: Double { min(width, height) }

    // MARK: Falling thoughts

    func trail(from star: CGPoint, age: TimeInterval) -> [Brushstroke] {
        let progress = age / Session.trailDuration
        let x0 = Double(star.x), y0 = Double(star.y)
        let bend = x0 < width / 2 ? 1.0 : -1.0
        let cream = rgb(0xffe9b3), ember = rgb(0xffba66)
        var dots: [Sprite] = [], sparks: [Sprite] = [], halo: [Sprite] = []

        for k in stride(from: 42, through: 0, by: -1) {
            let u = progress - Double(k) * 0.005
            guard u >= 0, u < 1 else { continue }
            let x = x0 + (width * 0.5 - x0) * u + bend * width * 0.08 * sin(u * .pi)
            let y = y0 + (height * 0.94 - y0) * pow(u, 1.65)
            let alpha = pow(1 - Double(k) / 43, 2) * (1 - u * u * u)
            let radius = (k == 0 ? 4 : 1.4) * (1 - u * 0.8)
            dots.append(.dot(x: x, y: y, radius: radius, alpha: alpha, color: cream))
            if k == 0 {
                halo.append(.glow(x: x, y: y, radius: radius + 12, alpha: alpha * 0.8, color: rgb(0xff9c39)))
            }
            if k % 2 == 1 {
                let k = Double(k)
                sparks.append(.speck(x: x + sin(k * 45) * k * 0.43, y: y - k * 0.32, size: 1.5, alpha: alpha, color: ember))
            }
        }
        return [Brushstroke(ink: .brightGlow, sprites: halo), Brushstroke(ink: .brightDot, sprites: dots),
                Brushstroke(ink: .speck, sprites: sparks)]
    }

    // MARK: 3 AM Rescue

    func rescue(at t: TimeInterval, shade: Double) -> [Brushstroke] {
        let breath = Breath.level(at: t)
        let pulse = breath * ease((t - 24) / 6)
        let falloff: SIMD4<Float> = [0.075, 0.68, 0.28, 0.14]
        var glows: [Sprite] = []

        if t > 4, t < Rescue.ends {
            let wash = ease((t - 4) / 12) * (1 - ease((t - 60) / 30))
            glows.append(.glow(x: width * 0.51, y: height * 0.49, radius: short * (0.84 + 0.16 * pulse),
                               alpha: wash * (0.085 + 0.085 * pulse), color: rgb(0x735a97), falloff: falloff))
            for i in 0..<24 {
                let n = Double(i)
                let angle = n * 2.39996, seed = n * 0.831, radius = Double(2 + (i * 7) % 9)
                let distance = 0.1 + 0.52 * (n * 0.371).truncatingRemainder(dividingBy: 1)
                let age = ease((t - 6 - seed * 0.55) / 15) * (1 - ease((t - 60 - seed * 0.68) / 17))
                guard age > 0 else { continue }
                let zoom = reduceMotion ? 1 : 1 + 0.39 * sin(t * 0.057 + seed) + 0.085 * pulse
                let x = width * (0.5 + cos(angle) * distance * zoom)
                let y = height * (0.5 + sin(angle) * distance * zoom)
                let alpha = age * (0.31 + 0.18 * sin(seed + t * 0.27) + 0.23 * pulse)
                glows.append(.glow(x: x, y: y, radius: radius * zoom * 1.8, alpha: alpha,
                                   color: rgb(0xffca7e), falloff: falloff))
                glows.append(.glow(x: x, y: y, radius: radius * zoom * 4, alpha: 0.24 * alpha,
                                   color: rgb(0xef8439), falloff: falloff))
            }
        }
        let black = shade + (1 - shade) * ease(t / Rescue.titleGone)
        return [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0), alpha: black)]),
                Brushstroke(ink: .glow, sprites: glows)]
    }

    // MARK: Descent and rest

    func journey(at t: TimeInterval) -> [Brushstroke] {
        guard t >= 0 else { return [] }
        if let numeral = Journey.numeral(at: t) {
            let p = numeral.progress
            let scale = reduceMotion ? 0.21 : 0.105 / pow(1 - 0.979 * p, 1.1)
            let alpha = 0.75 * ease(p / 0.23) * (1 - ease((p - 0.82) / 0.18))
            return [Brushstroke(ink: .numeral, sprites: digits(numeral.value, scale: scale, alpha: alpha))]
        }

        var strokes = [Brushstroke(ink: .fill, sprites: [
            .cover(size, color: rgb(0), alpha: ease((t - 30) / 9)),
            .cover(size, color: rgb(0), alpha: ease((t - 30) / 9) * 0.2)
        ])]
        strokes += afterglow(at: t - 30)
        let light = Journey.light(at: t)
        if t >= 34, light > 0 {
            strokes += acceleration(at: t)
            strokes += bed(at: t, light: light)
            if let cue = Journey.cue(at: t) { strokes += self.cue(cue.isInhale, progress: cue.progress) }
        }
        if light < 1 { strokes.append(Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0), alpha: 1 - light)])) }
        return strokes
    }

    private func digits(_ value: Int, scale: Double, alpha: Double) -> [Sprite] {
        let unit = short * scale / 100
        func digit(_ index: Int, offset: Double) -> Sprite {
            let reach = Float(Numerals.reach * unit)
            return Sprite(center: [Float(width / 2 + offset * unit), Float(height / 2)], axisX: [reach, 0], axisY: [0, reach],
                          alpha: Float(alpha), color: rgb(0xffc373), shape: [Float(index), Float(unit), 0, 0])
        }
        return value == 10 ? [digit(1, offset: -49), digit(0, offset: 49)] : [digit(value, offset: 0)]
    }

    private func afterglow(at u: TimeInterval) -> [Brushstroke] {
        var strokes: [Brushstroke] = []
        if u < 2 {
            let alpha = 0.74 * ease(u / 0.5) * (1 - ease((u - 1) / 0.9))
            strokes.append(Brushstroke(ink: .numeral, sprites: digits(0, scale: 0.095 - 0.078 * ease(u / 2), alpha: alpha)))
        }
        let glow = ease((u - 1) / 1.35) * (1 - ease((u - 2.4) / 4))
        if glow > 0 {
            strokes.append(Brushstroke(ink: .glow, sprites: [
                .glow(x: width / 2, y: height / 2, radius: short * (0.035 + 0.22 * ease((u - 1) / 3)),
                      alpha: glow * 0.42, color: rgb(0xffad53)),
                .glow(x: width / 2, y: height / 2, radius: short * 0.038, alpha: glow * 0.85, color: rgb(0xffe3aa))
            ]))
        }
        return strokes
    }

    private func acceleration(at t: TimeInterval) -> [Brushstroke] {
        let elapsed = max(0, t - Journey.breathingBegins)
        let phase = elapsed.truncatingRemainder(dividingBy: 10)
        let exhaled = phase < 4 ? 0 : 1 - Breath.level(at: elapsed)
        let shrink = min(1, ((elapsed / 10).rounded(.down) + exhaled) / 10)
        let presence = ease((t - 34) / 3) * (1 - shrink)
        guard presence > 0 else { return [] }

        let travel = reduceMotion ? 0 : ease((t - 34) / 8) * 1.4
        let arrival = ease((t - 39) / 9)
        let warm = rgb(0xffe1b0), cool = rgb(0xb7ccff)
        var specks: [Sprite] = []
        specks.reserveCapacity(384)
        for i in 1..<385 {
            let n = Double(i)
            let z = (n * 0.754877666 + travel).truncatingRemainder(dividingBy: 1)
            let distance = short * 0.058 / (1.06 - z)
            let alpha = presence * (1 - arrival * 0.78) * (0.24 + 0.42 * Double(i % 5) / 5) * sin(z * .pi)
            specks.append(.speck(x: width / 2 + cos(n * 2.39996) * distance, y: height / 2 + sin(n * 2.39996) * distance,
                                 size: 0.42 + 1.45 * z * z, alpha: alpha, color: i % 3 == 0 ? cool : warm))
        }
        return [Brushstroke(ink: .glow, sprites: [.glow(x: width / 2, y: height / 2, radius: short * 0.87,
                                                        alpha: presence * 0.56, color: rgb(0x273554))]),
                Brushstroke(ink: .speck, sprites: specks)]
    }

    private func bed(at t: TimeInterval, light: Double) -> [Brushstroke] {
        let arrival = ease((t - 39) / 9)
        guard arrival > 0 else { return [] }
        let breath = Breath.level(at: t - Journey.breathingBegins)
        let swell = reduceMotion ? 0 : breath
        let alpha = arrival * light * (1 - 0.75 * ease((t - 91) / 58))
        var strokes = [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0x0b0a17), alpha: alpha)])]

        // The clouds are drawn for a square and stretched to the screen after turning.
        let cloudScale = (1 + 0.046 * swell) * (1 + 0.32 * (1 - arrival)) * (1 + 0.28 * ease((t - 110) / 42))
        for (index, picture) in [Picture.cloudA, .cloudB].enumerated() {
            let angle = reduceMotion ? 0 : (index == 0 ? -1 : 1) * t * 0.004
            let reach = 560 * cloudScale
            let axisX = SIMD2(Float(cos(angle) * reach * width / 1000), Float(sin(angle) * reach * height / 1000))
            let axisY = SIMD2(Float(-sin(angle) * reach * width / 1000), Float(cos(angle) * reach * height / 1000))
            strokes.append(picture, Sprite(center: [Float(width / 2), Float(height / 2)], axisX: axisX, axisY: axisY,
                                           alpha: Float(alpha * (index == 0 ? 0.95 : 0.65)), color: rgb(0xffffff)))
        }

        // Bed coordinates: origin at the middle of the mattress, one unit per prototype pixel.
        let sway = reduceMotion ? 0 : sin(t * 0.22) * short * 0.006
        let unit = min(width / 850, height / 700, 1.2) * (0.55 + 0.45 * arrival) * (1 + 0.033 * swell)
        let originX = width / 2, originY = height * (0.5 - 0.095) + sway
        func image(x: Double, y: Double, halfWidth: Double, halfHeight: Double, angle: Double = 0, alpha: Double) -> Sprite {
            let c = cos(angle), s = sin(angle)
            return Sprite(center: [Float(originX + x * unit), Float(originY + y * unit)],
                          axisX: [Float(c * halfWidth * unit), Float(s * halfWidth * unit)],
                          axisY: [Float(-s * halfHeight * unit), Float(c * halfHeight * unit)],
                          alpha: Float(alpha), color: rgb(0xffffff))
        }
        let bedAlpha = alpha * (1 - ease((t - 124) / 23))
        strokes.append(.bed, image(x: 0, y: 0, halfWidth: 350, halfHeight: 195, alpha: bedAlpha))

        // The blanket rises from its lower edge, which stays where it is.
        let rise = 1 + 0.105 * swell
        strokes.append(.quilt, image(x: 0, y: 48 - 48 * rise, halfWidth: 240, halfHeight: 120 * rise, alpha: bedAlpha))

        for n in 0..<3 {
            let life = reduceMotion ? (Double(n) + 0.5) / 3
                : ((t - 40) / 12 + Double(n) / 3).truncatingRemainder(dividingBy: 1)
            guard life >= 0 else { continue }
            let side = 28 + 42 * life
            let presence = reduceMotion ? 1 : ease(life / 0.14) * ease((1 - life) / 0.16)
            strokes.append(.zed, image(x: -131 + 95 * life, y: -59 - 107 * life + 8 * sin(life * 5),
                                       halfWidth: side / 2, halfHeight: side / 2,
                                       angle: -0.22 + 0.13 * sin(6 * life), alpha: bedAlpha * presence))
        }

        let lamp = alpha * (0.84 + 0.16 * swell) * (1 - ease((t - 140) / 16))
        let lampX = originX - 264 * unit, lampY = originY + 34 * unit
        let flames: [(radius: Double, color: UInt32, alpha: Double)] = [
            (93 + 18 * swell, 0xff8f22, lamp * 0.5), (39, 0xffbe44, lamp), (18, 0xfff4b1, lamp), (10, 0xfffef5, lamp)
        ]
        strokes.append(Brushstroke(ink: .brightGlow, sprites: flames.map {
            .glow(x: lampX, y: lampY, radius: $0.radius * unit, alpha: $0.alpha, color: rgb($0.color))
        }))
        return strokes
    }

    private func cue(_ isInhale: Bool, progress p: Double) -> [Brushstroke] {
        let picture = isInhale ? Picture.inhale : .exhale
        guard let art = cueSizes[picture] else { return [] }
        let scale = reduceMotion ? 1 : 0.67 / (1 - 0.84 * p)
        let artWidth = Double(art.width), artHeight = Double(art.height)
        let w = min(width * 0.56, short * 0.48 * artWidth / 600) * scale
        let alpha = 0.85 * ease(p / 0.22) * (1 - ease((p - 0.57) / 0.43))
        return [Brushstroke(ink: .picture(picture), sprites: [
            Sprite(center: [Float(width / 2), Float(height * 0.635)], axisX: [Float(w / 2), 0],
                   axisY: [0, Float(w * artHeight / artWidth / 2)], alpha: Float(alpha), color: rgb(0xffdaa7))
        ])]
    }
}

private extension Array where Element == Brushstroke {
    mutating func append(_ picture: Picture, _ sprite: Sprite) {
        append(Brushstroke(ink: .picture(picture), sprites: [sprite]))
    }
}

/// A sparse field drifting towards the viewer. Moving deeper carries every star closer.
final class StarField {
    private struct Star {
        var z: Double
        let x = Double.random(in: -1.2...1.2)
        let y = Double.random(in: -0.95...0.95)
        let speed = Double.random(in: 0.045...0.096) // depth per second
        let size = Double.random(in: 0.8...2.0)
        let peak = Double.random(in: 0.16...0.38)
        let color = rgb(Double.random(in: 0...1) < 0.14 ? 0xf5a623 : [0xe8d5c4, 0xc9b7a2, 0xa89880][Int.random(in: 0...2)])
    }

    private(set) var sprites: [Sprite] = []
    private var stars: [Star] = []
    private var size = CGSize.zero
    private var lastDepth = 0.0

    func populate(for size: CGSize) {
        self.size = size
        let count = min(85, Int(size.width * size.height / 14_000))
        stars = (0..<count).map { _ in Star(z: Double.random(in: 0.05...1)) }
    }

    func advance(by delta: TimeInterval, depth: Double, breath: Double, camera: CGPoint) {
        let travel = max(0, depth - lastDepth) * 0.24
        lastDepth = depth

        let width = Double(size.width), height = Double(size.height)
        let centerX = width / 2 - Double(camera.x)
        let lift = min(width, height) * (0.14 + 0.055 * breath) * 0.18
        let centerY = height * (0.58 - 0.07 * depth) - Double(camera.y) - lift
        let reach = max(width, height) * 0.62 * 0.36

        sprites.removeAll(keepingCapacity: true)
        for index in stars.indices {
            stars[index].z -= stars[index].speed * delta + travel
            let star = stars[index]
            let x = centerX + star.x * reach / star.z
            let y = centerY + star.y * reach / star.z
            let inView = x > -40 && x < width + 40 && y > -40 && y < height + 40
            guard star.z > 0.04, inView else {
                stars[index] = Star(z: 1)
                continue
            }
            let near = star.z > 0.55 ? (1 - star.z) / 0.45 : min(1, (star.z - 0.04) / 0.18)
            let edge = max(abs(x - centerX) / (width * 0.52), abs(y - height / 2) / (height * 0.52))
            let border = min(1, max(0, 1 - (edge - 0.8) / 0.25))
            let radius = min(2.6, star.size * (0.45 + (1 - star.z) * 1.45))
            sprites.append(.dot(x: x, y: y, radius: radius, alpha: star.peak * near * border, color: star.color))
        }
    }
}
