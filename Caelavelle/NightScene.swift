import Foundation

/// A picture prepared once and drawn many times.
enum Picture: Hashable, CaseIterable {
    case cloudA, cloudB, bed, quilt, zed, scenery, sleeper, blanket, lamp, inhale, exhale
    /// The whole sleeper and their surroundings as they look when they arrive.
    case arrival
    case crescent, eyelid, spark
    case silverHalo, milkyWay, aurora
    /// The words of the title.
    case title
}

/// How a group of sprites is painted.
enum Ink: Hashable {
    case fill, speck, dot, glow
    /// Like `dot` and `glow`, but adding light.
    case brightDot, brightGlow, brightSpeck
    /// A wide, very soft glow, over what is behind it or adding light.
    case bloom, brightBloom
    /// A thin circle of light, and one strip of an aurora.
    case brightRing, brightCurtain
    /// A soft ring of pressure, and a small four-pointed star.
    case brightWave, brightStar
    case picture(Picture), brightPicture(Picture)
    /// Cut away along a soft wave: the shape holds its position, its width and its direction.
    case sweptPicture(Picture)
    /// Out of focus: the shape holds the radius as a share of the picture.
    case softPicture(Picture)
    /// Lettering out of focus, like `softPicture`.
    case softLettering(Picture)
    /// Whole-screen layers: the depth behind the moon, the violet between two scenes, and the mist.
    case moonDepth, violet, mist
    /// Points of light inside the crescent, and the glow of the circle.
    case glints, circleGlow
    /// Swarms that the GPU moves by itself.
    case number(Int), phraseGrains, phraseLights, arrivalGrains, ring(Int), streaks, figure, circle
}

struct Brushstroke {
    let ink: Ink
    var sprites: [Sprite] = []
    var motion = Motion()
}

/// A place to draw from: an origin and two axes, moved about as on an HTML canvas.
private struct Easel {
    var origin: SIMD2<Double>
    var axisX = SIMD2(1.0, 0.0)
    var axisY = SIMD2(0.0, 1.0)

    init(x: Double, y: Double) { origin = [x, y] }

    func moved(_ x: Double, _ y: Double) -> Easel {
        var easel = self
        easel.origin = point(x, y)
        return easel
    }

    func scaled(_ x: Double, _ y: Double) -> Easel {
        var easel = self
        easel.axisX = axisX * x
        easel.axisY = axisY * y
        return easel
    }

    func scaled(_ scale: Double) -> Easel { scaled(scale, scale) }

    func turned(_ angle: Double) -> Easel {
        var easel = self
        let c = cos(angle), s = sin(angle)
        easel.axisX = axisX * c + axisY * s
        easel.axisY = axisY * c - axisX * s
        return easel
    }

    func point(_ x: Double, _ y: Double) -> SIMD2<Double> { origin + axisX * x + axisY * y }

    /// A picture placed by its top left corner and size, as `drawImage` does.
    func image(_ x: Double, _ y: Double, _ width: Double, _ height: Double, alpha: Double) -> Sprite {
        let center = point(x + width / 2, y + height / 2)
        let right = axisX * (width / 2), down = axisY * (height / 2)
        return Sprite(center: SIMD2<Float>(center), axisX: SIMD2<Float>(right), axisY: SIMD2<Float>(down),
                      alpha: Float(alpha), color: .one)
    }

    func glow(_ x: Double, _ y: Double, radius: Double, alpha: Double, color: UInt32) -> Sprite {
        let center = point(x, y), scale = (axisX * axisX).sum().squareRoot()
        return .glow(x: center.x, y: center.y, radius: radius * scale, alpha: alpha, color: rgb(color))
    }
}

/// Composes every scene, back to front, apart from the light behind the title.
/// Only arithmetic: it turns a moment into sprites and knows nothing about Metal.
struct NightScene {
    let size: CGSize
    let reduceMotion: Bool
    /// Cue artwork size in the prototype's pixels, by picture.
    let cueSizes: [Picture: CGSize]
    var world = World.cozyBed

    private var width: Double { Double(size.width) }
    private var height: Double { Double(size.height) }
    private var short: Double { min(width, height) }

    // MARK: Falling thoughts

    /// A pulse of light where the star was, its slow fall, and the glow it leaves far below.
    func trail(from star: CGPoint, serial: Int, age: TimeInterval) -> [Brushstroke] {
        let fall = Fall(serial: serial, reduceMotion: reduceMotion), age = max(0, age)
        let x0 = Double(star.x), y0 = Double(star.y)
        let side = x0 < width / 2 ? 1.0 : -1.0
        let shift = ((Double(serial) * 0.61803398875).truncatingRemainder(dividingBy: 1) - 0.5) * 0.075
        let x1 = width * min(0.73, max(0.27, 0.5 + (x0 / max(width, 1) - 0.5) * 0.52 + shift)), y1 = height * 0.961
        let t = (age - fall.delay) / fall.duration
        var waves: [Sprite] = [], glows: [Sprite] = [], dots: [Sprite] = [], sparks: [Sprite] = [], stars: [Sprite] = []

        let pulse = age / (reduceMotion ? 0.26 : 0.74)
        if pulse < 1 {
            let expansion = 1 - pow(1 - pulse, 2.4)
            let core = 0.46 * (1 - ease(age / 0.21))
            glows.append(.glow(x: x0, y: y0, radius: 11 + 14 * expansion, alpha: core * 0.65, color: rgb(0xffe0ac),
                               falloff: [0.23, 0.385, 0.6, 0.2]))
            if !reduceMotion {
                let reach = 7 + min(short * 0.23, 94) * expansion, tilt = side * 0.19, squeeze = 0.62 + 0.12 * expansion
                waves.append(Sprite(center: [Float(x0), Float(y0)],
                                    axisX: [Float(cos(tilt) * reach), Float(sin(tilt) * reach)],
                                    axisY: [Float(-sin(tilt) * reach * squeeze), Float(cos(tilt) * reach * squeeze)],
                                    alpha: Float(0.78 * pow(1 - pulse, 1.9) * ease(pulse / 0.07)), color: .one))
            }
        }
        if t < 0 {
            // The tap has a moment to breathe before the star descends.
            dots.append(.dot(x: x0, y: y0, radius: 2.5 + 1.2 * sin(.pi * age / max(0.001, fall.delay)), alpha: 0.88, color: rgb(0xfff0c4)))
        } else if t <= 1.22 {
            let cream = rgb(0xffe9b3), blue = rgb(0xc0cee6), ember = rgb(0xffbd77)
            let count = reduceMotion ? 9 : 56, step = reduceMotion ? 0.009 : 0.0038
            for k in stride(from: count, through: 0, by: -1) {
                let n = Double(k), u = t - n * step
                guard u >= 0, u < 1 else { continue }
                let x = x0 + (x1 - x0) * u + side * short * 0.066 * sin(.pi * u)
                let y = y0 + (y1 - y0) * pow(u, 1.56)
                let tail = pow(1 - n / Double(count + 1), 2.3), descent = 1 - 0.72 * u
                let shimmer = 0.83 + 0.17 * sin(age * 5 + Double(serial) * 3 + n * 1.7)
                let alpha = tail * (1 - pow(u, 5) * 0.78) * shimmer
                guard k > 0 else {
                    glows.append(.glow(x: x, y: y, radius: 14 * descent + 3, alpha: alpha * 0.76, color: rgb(0xffd79a),
                                       falloff: [0.18, 0.434, 0.6, 0.212]))
                    let radius = Float(3.3 * descent + 0.65)
                    stars.append(Sprite(center: [Float(x), Float(y)], axisX: [radius + 1, 0], axisY: [0, radius * 1.6 + 1],
                                        alpha: Float(alpha), color: rgb(0xfff0cb), shape: [radius, radius * 1.6, radius + 1, radius * 1.6 + 1]))
                    continue
                }
                dots.append(.dot(x: x, y: y, radius: (0.38 + 1.05 * tail) * descent, alpha: alpha, color: k % 5 == 0 ? blue : cream))
                if !reduceMotion, k % 3 == 0 {
                    let scatter = (1 - tail) * 7
                    sparks.append(.speck(x: x + sin(n * 14.12 + Double(serial)) * scatter, y: y + cos(n * 17.51) * scatter,
                                         size: 1, alpha: alpha * 0.58, color: ember))
                }
            }
        }
        let sunk = (age - fall.delay - fall.duration) / fall.afterglow
        if sunk >= 0, sunk <= 1 {
            // The night takes the thought in: a distant light that slowly blooms and goes.
            let radius = min(106, short * 0.19) * (0.32 + 0.83 * ease(sunk)) + 10
            var glow = Sprite.glow(x: x1, y: y1, radius: radius, alpha: 0.31 * 0.58 * ease(sunk / 0.13) * pow(1 - sunk, 1.6),
                                   color: rgb(0xffcc8a), falloff: [0.2, 0.517, 0.58, 0.155])
            glow.axisY *= 0.37
            glows.append(glow)
        }
        return [Brushstroke(ink: .brightWave, sprites: waves), Brushstroke(ink: .brightGlow, sprites: glows),
                Brushstroke(ink: .brightDot, sprites: dots), Brushstroke(ink: .speck, sprites: sparks),
                Brushstroke(ink: .brightStar, sprites: stars)]
    }

    /// Lights of the thoughts kept for tomorrow, rising to their places. `departures` holds the age of each.
    func savedLights(_ departures: [(from: CGPoint, age: TimeInterval)], opacity: Double) -> [Brushstroke] {
        guard opacity > 0 else { return [] }
        var glows: [Sprite] = [], specks: [Sprite] = []
        for (index, light) in departures.enumerated() {
            let p = reduceMotion ? 1 : ease(light.age / 2.6), home = ThoughtLayout.savedLight(index, in: size)
            let x = Double(light.from.x) + Double(home.x - light.from.x) * p
            let y = Double(light.from.y) + Double(home.y - light.from.y) * p, side = 3 - 2 * p
            glows.append(.glow(x: x, y: y, radius: 9 * (1 - 0.5 * p), alpha: 0.65 * 0.333 * opacity, color: rgb(0xffcf89), falloff: Self.linear))
            specks.append(.speck(x: x - side / 2, y: y - side / 2, size: side, alpha: 0.65 * opacity, color: rgb(0xffe3a8)))
        }
        return [Brushstroke(ink: .glow, sprites: glows), Brushstroke(ink: .speck, sprites: specks)]
    }

    /// A glow that fades evenly from its middle to its edge.
    private static let linear: SIMD4<Float> = [0.25, 0.75, 0.75, 0.25]

    // MARK: The moon

    /// The living crescent, its closed eye and the diamond. `flight` is how far the stars have streamed,
    /// `cover` how far everything has already sunk into the violet.
    func moon(at t: TimeInterval, flight: Double, cover: Double) -> [Brushstroke] {
        let side = Moon.side(in: size), scale = side / 1024, pulse = 0.5 + 0.5 * sin(t * 0.98)
        let art = Easel(x: width / 2 - side / 2, y: height / 2 - side / 2).scaled(scale)
        let blur = reduceMotion ? 0 : cover * cover * 13 / side
        func layer(_ picture: Picture, _ easel: Easel, alpha: Double) -> Brushstroke {
            var sprite = easel.image(0, 0, 1024, 1024, alpha: alpha)
            sprite.shape.x = Float(blur)
            return Brushstroke(ink: blur * side < 0.2 ? .picture(picture) : .softPicture(picture), sprites: [sprite])
        }

        var stream = Motion()
        stream.middle = SIMD2(Float(width / 2), Float(height / 2))
        stream.stretch = stream.middle
        stream.size = Float(side)
        stream.time = Float(flight)
        stream.progress = Float(cover)
        stream.isStill = reduceMotion ? 1 : 0

        let crescent = art.moved(512, 495).scaled(0.996 + 0.008 * pulse).moved(-512, -495)
        let lid = art.moved(605, 515 + 2 * sin(t * 0.78)).scaled(1, 0.98 + 0.035 * pulse).moved(-605, -515)
        let spark = art.moved(615, 352).scaled(0.88 + 0.19 * pulse).moved(-615, -352)
        var lidGlow = lid.image(0, 0, 1024, 1024, alpha: 0.4 * (0.8 + 0.19 * pulse))
        lidGlow.shape.x = Float(max(blur, 2.5 / side))

        var glints = crescent.image(0, 0, 1024, 1024, alpha: 1 - cover)
        glints.shape.x = Float(t)

        let diamond = Moon.diamond(in: size), breath = reduceMotion ? 0.5 : ease(0.5 - 0.5 * cos(t / 6 * 2 * .pi))
        let near = max(76, side * 0.19) * 0.4 * (0.77 + 0.43 * breath)
        let glows: [Sprite] = [
            .glow(x: Double(diamond.x), y: Double(diamond.y), radius: side * (0.06 + 0.038 * pulse),
                  alpha: 0.09 + 0.1 * pulse, color: rgb(0xfff2d6), falloff: [0.2, 0.459, 0.6, 0.2295]),
            .glow(x: Double(diamond.x), y: Double(diamond.y), radius: near * 0.65 * 1.414,
                  alpha: 0.04 + 0.17 * breath, color: rgb(0xfff2d6), falloff: Self.linear)
        ]
        return [Brushstroke(ink: .moonDepth, sprites: [.cover(size, color: .one, alpha: 1)]),
                Brushstroke(ink: .streaks, motion: stream),
                layer(.crescent, crescent, alpha: 0.91 + 0.085 * pulse),
                Brushstroke(ink: .glints, sprites: [glints]),
                Brushstroke(ink: .softPicture(.eyelid), sprites: [lidGlow]),
                layer(.eyelid, lid, alpha: 0.8 + 0.19 * pulse),
                layer(.spark, spark, alpha: 0.79 + 0.21 * pulse),
                Brushstroke(ink: .brightGlow, sprites: glows)]
    }

    /// Matte violet between two scenes.
    func violet(_ alpha: Double) -> [Brushstroke] {
        alpha > 0 ? [Brushstroke(ink: .violet, sprites: [.cover(size, color: .one, alpha: alpha)])] : []
    }

    func black(_ alpha: Double) -> [Brushstroke] {
        alpha > 0 ? [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0), alpha: alpha)])] : []
    }

    // MARK: The sky of thoughts

    /// Three skies that melt into one another behind a figure that breathes. `dissolved` runs from 0 to 1.
    func sky(at time: TimeInterval, figure: ThoughtLayout.Figure, dissolved: Double) -> [Brushstroke] {
        let t = reduceMotion ? 0 : time
        let breath = 0.5 - 0.5 * cos(t * 0.785), cx = width / 2, cy = figure.heart, s = figure.scale
        let resting = ThoughtLayout.restingFigure(in: size)
        let lift = cy - resting.heart

        // Each sky takes 20 seconds to become the next.
        let phase = (t / 20).truncatingRemainder(dividingBy: 3), old = Int(phase), next = (old + 1) % 3
        let blend = (1 - cos(.pi * (phase - Double(old)))) / 2
        func painting(_ index: Int, _ alpha: Double) -> Brushstroke {
            .picture(SkyPainting.pictures[index], Easel(x: 0, y: lift).image(0, 0, width, height, alpha: alpha))
        }
        var strokes = [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0x070b16), alpha: 1)]), painting(old, 1)]
        if blend > 0 { strokes.append(painting(next, blend)) }

        var specks: [Sprite] = [], blooms: [Sprite] = [], flares: [Sprite] = []
        func flare(_ x: Double, _ y: Double, _ radius: Double, _ alpha: Double) {
            blooms.append(.glow(x: x, y: y, radius: radius * 3.8, alpha: alpha * 0.37, color: rgb(0xfff9e7)))
            let a = Float(radius * 0.74), b = Float(radius)
            flares.append(Sprite(center: [Float(x), Float(y)], axisX: [a + 1, 0], axisY: [0, b + 1], alpha: Float(alpha),
                                 color: rgb(0xfffbef), shape: [a, b, a + 1, b + 1]))
        }
        for (index, star) in Presence.shared.stars.enumerated() {
            let x = star.x * width + cos(star.phase + t * 0.15) * 4, y = star.y * height + sin(star.phase + t * 0.16) * 5
            let alpha = star.strength * (0.39 + 0.23 * sin(star.phase + t * 0.75))
            specks.append(.speck(x: x, y: y, size: star.strength * 1.4, alpha: alpha, color: .one))
            if index % 19 == 0, abs(star.x - 0.5) > 0.19 { flare(x, y, 2 + star.strength * 5, min(1, alpha + 0.14)) }
        }
        blooms.append(.glow(x: cx, y: cy, radius: s * 33, alpha: 0.04 + 0.03 * breath, color: rgb(0xcad7ef)))
        let halo = next == 0 ? blend : old == 0 ? 1 - blend : 0
        if halo > 0 { flare(cx, middleOfHalo(cy, resting), 1.8 * resting.scale, halo * (0.77 + 0.2 * breath)) }
        strokes += [Brushstroke(ink: .brightSpeck, sprites: specks), Brushstroke(ink: .brightBloom, sprites: blooms),
                    Brushstroke(ink: .brightStar, sprites: flares)]

        // A little darkness behind the figure keeps it clear of the brighter skies.
        let shade = 0.34 + 0.24 * pow(max(0, cos((t - 20) * .pi / 30)), 2), light = 1 - ease(dissolved / 0.55)
        strokes.append(Brushstroke(ink: .bloom, sprites: [
            .glow(x: cx, y: cy - 7 * s, radius: 28 * s, alpha: shade, color: rgb(0x04060e))
        ]))
        guard dissolved < 1 else { return strokes }

        let top = cy - (44 + 0.72 * breath) * s
        let glows: [Sprite] = [
            (0.0, 43.0, 46.0, 41.0, 0.07 + breath * 0.035), (0, 35, 28, 32, 0.26 + breath * 0.14),
            (0, 55, 34, 18, 0.14 + breath * 0.07), (0, 56, 8, 7, 0.24 + 0.08 * breath)
        ].map { x, y, rx, ry, alpha in
            var glow = Sprite.glow(x: cx + x * s, y: top + y * s, radius: rx * s, alpha: light * alpha * 0.43, color: .one, falloff: Self.linear)
            glow.axisY = [0, Float(ry * s)]
            return glow
        }
        var motion = Motion()
        motion.middle = SIMD2(Float(cx), Float(top))
        motion.size = Float(s)
        motion.alpha = Float(breath)
        motion.progress = Float(dissolved)
        motion.time = Float(t)
        motion.front = Float(44 + (height / 2 - cy) / s) // where the dust gathers as it goes
        motion.isStill = reduceMotion ? 1 : 0
        blooms = []
        flares = []
        flare(cx, cy + s * (12 - 1.3 * breath), s * (0.98 + 0.2 * breath), 0.4 * light)
        return strokes + [Brushstroke(ink: .brightGlow, sprites: glows), Brushstroke(ink: .figure, motion: motion),
                          Brushstroke(ink: .brightBloom, sprites: blooms), Brushstroke(ink: .brightStar, sprites: flares)]
    }

    /// The star at the top of the silver halo, which was painted for the resting figure.
    private func middleOfHalo(_ heart: Double, _ resting: ThoughtLayout.Figure) -> Double { heart - resting.scale * 36 }

    func mist(at age: TimeInterval) -> [Brushstroke] {
        let down = Mist.down(at: age, reduceMotion: reduceMotion)
        guard age > 0, down < 1 else { return [] }
        var sheet = Sprite.cover(size, color: .one, alpha: 1)
        sheet.shape = [Float(Mist.up(at: age, reduceMotion: reduceMotion)), Float(down), reduceMotion ? 0 : Float(age * 3), 0]
        return [Brushstroke(ink: .mist, sprites: [sheet])]
    }

    // MARK: Falling into Sleep

    /// Darkness falls over the light, the letters stay warm for a while, then travel into one breathing circle.
    func title(at t: TimeInterval) -> [Brushstroke] {
        let look = Title.look(at: t, reduceMotion: reduceMotion)
        var strokes: [Brushstroke] = []
        if look.dark > 0 {
            strokes.append(Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0x030306), alpha: look.dark)]))
        }
        if look.ink > 0 {
            let easel = Easel(x: width / 2, y: height / 2).scaled(look.scale)
            var letters = easel.image(-width / 2, -height / 2, width, height, alpha: look.ink)
            letters.color = rgb(0xeadac4)
            var glow = letters
            glow.color = rgb(0xffe1be)
            glow.alpha *= 0.34
            glow.shape.x = Float(3.5 / width)
            strokes += [Brushstroke(ink: .softLettering(.title), sprites: [glow]), .picture(.title, letters)]
        }
        return strokes + circle(at: t)
    }

    private func circle(at t: TimeInterval) -> [Brushstroke] {
        guard t > 13, t < 29 else { return [] }
        let alpha = ease((t - 13) / 2.3) * (1 - ease((t - 24.3) / 4.7)), beat = reduceMotion ? 0 : sin((t - 21) * 0.91)
        let radius = short * 0.208 * (1 + 0.032 * beat + 0.09 * ease((t - 24) / 5))
        var motion = Motion()
        motion.middle = SIMD2(Float(width / 2), Float(height / 2))
        motion.stretch = SIMD2(Float(width), Float(height))
        motion.size = Float(radius)
        motion.feather = Float(max(0.52, min(1.9, short / 430)))
        motion.alpha = Float(alpha * (reduceMotion ? ease((t - 14.5) / 7.5) : 1))
        motion.time = Float(t)
        motion.isStill = reduceMotion ? 1 : 0
        return [Brushstroke(ink: .circleGlow, sprites: [
            .glow(x: width / 2, y: height / 2, radius: radius * 2.25, alpha: ease((t - 15) / 7) * alpha * (0.91 + 0.08 * beat), color: .one)
        ]), Brushstroke(ink: .circle, motion: motion)]
    }

    // MARK: 3 AM Rescue

    func rescue(at t: TimeInterval, visibility: Farewell.Visibility = .init()) -> [Brushstroke] {
        black(0.68 + 0.32 * ease(t / Rescue.titleGone)) + dream(at: t, arrival: Rescue.arrival, visibility: visibility, isRescue: true)
    }

    // MARK: Descent

    func journey(at t: TimeInterval, visibility: Farewell.Visibility = .init()) -> [Brushstroke] {
        guard t >= 0 else { return [] }
        if let numeral = Journey.numeral(at: t) {
            let scale = reduceMotion ? 0.21 : Journey.numeralScale(at: numeral.progress)
            return [number(numeral.value, scale: scale, alpha: Journey.numeralAlpha(numeral.value, at: numeral.progress),
                           progress: numeral.progress)]
        }

        guard t >= Journey.countdownEnds else { return [] }

        let after = t - Journey.countdownEnds
        var strokes = [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0), alpha: ease(after / 9))])]
        strokes += afterglow(at: after)
        if t >= Journey.wordsBegin { strokes += deepSky(at: t, presence: 1 - visibility.ringRelease) }
        if t >= Journey.wordsBegin, t < Journey.arrival { strokes += affirmation(at: t - Journey.wordsBegin) }
        strokes += dream(at: t, arrival: Journey.arrival, visibility: visibility, isRescue: false)
        if t >= Journey.ready, let cue = Breath.state(at: t - Journey.ready).cue { strokes += self.cue(cue) }
        return strokes
    }

    /// A number on its way to the viewer. Its points light up one after another.
    private func number(_ value: Int, scale: Double, alpha: Double, progress: Double) -> Brushstroke {
        var motion = Motion()
        motion.middle = SIMD2(Float(width / 2), Float(height / 2))
        motion.size = Float(short * scale / 100)
        motion.alpha = Float(alpha)
        motion.progress = Float(progress)
        // Zero is complete from the start.
        motion.morph = value == 0 ? -9 : value == 10 ? 0.27 : 0.16
        motion.isStill = reduceMotion ? 1 : 0
        return Brushstroke(ink: .number(value), motion: motion)
    }

    /// Zero recedes to a point and leaves a little warmth behind.
    private func afterglow(at u: TimeInterval) -> [Brushstroke] {
        var strokes: [Brushstroke] = []
        if u < 2 {
            let alpha = 0.74 * ease(u / 0.5) * (1 - ease((u - 1) / 0.9))
            strokes.append(number(0, scale: 0.095 - 0.078 * ease(u / 2), alpha: alpha, progress: 0))
        }
        if u > 1, u < 8 {
            let glow = ease((u - 1) / 1.35) * (1 - ease((u - 2.4) / 4))
            strokes.append(Brushstroke(ink: .glow, sprites: [
                .glow(x: width / 2, y: height / 2, radius: short * (0.035 + 0.22 * ease((u - 1) / 3)),
                      alpha: glow * 0.42, color: rgb(0xffad53)),
                .glow(x: width / 2, y: height / 2, radius: short * 0.038, alpha: glow * 0.85, color: rgb(0xffe3aa))
            ]))
        }
        return strokes
    }

    /// Blue haze and stars that the viewer keeps falling through.
    private func deepSky(at t: TimeInterval, presence: Double) -> [Brushstroke] {
        let presence = ease((t - Journey.wordsBegin) / 3) * presence
        guard presence > 0 else { return [] }
        let travel = reduceMotion ? 0 : ease((t - Journey.wordsBegin) / (Journey.ready - Journey.wordsBegin)) * 0.67
        let arrival = ease((t - Journey.arrival) / Formation.ring)
        var haze = [Sprite.glow(x: width / 2, y: height / 2, radius: short * 0.9, alpha: presence * 0.43, color: rgb(0x273554))]
        if arrival < 1 {
            haze.append(.glow(x: width / 2, y: height / 2, radius: short * 0.66,
                              alpha: presence * (1 - arrival) * 0.22, color: rgb(0x244582)))
        }
        let warm = rgb(0xffe1b0), cool = rgb(0xa8c3ff)
        var specks: [Sprite] = []
        specks.reserveCapacity(384)
        for i in 1..<385 {
            let n = Double(i)
            let z = (n * 0.754877666 + travel).truncatingRemainder(dividingBy: 1)
            let distance = short * 0.058 / (1.06 - z)
            let alpha = presence * (1 - arrival * 0.78) * (0.17 + 0.35 * Double(i % 5) / 5) * sin(z * .pi)
            specks.append(.speck(x: width / 2 + cos(n * 2.39996) * distance, y: height / 2 + sin(n * 2.39996) * distance,
                                 size: 0.42 + 1.45 * z * z, alpha: max(0, alpha), color: i % 5 == 0 ? warm : cool))
        }
        return [Brushstroke(ink: .glow, sprites: haze), Brushstroke(ink: .speck, sprites: specks)]
    }

    /// One constellation that forms three phrases while it travels straight towards the viewer.
    private func affirmation(at t: TimeInterval) -> [Brushstroke] {
        let phase = Affirmation.phase(at: t)
        var motion = Motion()
        motion.middle = SIMD2(Float(width / 2), Float(height / 2))
        motion.stretch = SIMD2(Float(width / 2), Float(height / 2))
        motion.size = Float(min(width, height * 1.25, 1100))
        motion.time = Float(t)
        motion.morph = Float(phase.morph)
        motion.from = Float(phase.from)
        motion.to = Float(phase.to)
        motion.isStill = reduceMotion ? 1 : 0
        return [Brushstroke(ink: .phraseGrains, motion: motion), Brushstroke(ink: .phraseLights, motion: motion)]
    }

    private func cue(_ cue: Breath.Cue) -> [Brushstroke] {
        let picture = cue.isInhale ? Picture.inhale : .exhale, p = cue.progress
        guard let art = cueSizes[picture] else { return [] }
        let scale = reduceMotion ? 1 : 0.67 / (1 - 0.73 * p)
        let artWidth = Double(art.width), artHeight = Double(art.height)
        let w = min(width * 0.56, short * 0.48 * artWidth / 600) * scale
        let alpha = 0.85 * ease(p / 0.18) * (1 - ease((p - 0.76) / 0.24))
        return [Brushstroke(ink: .picture(picture), sprites: [
            Sprite(center: [Float(width / 2), Float(height * 0.635)], axisX: [Float(w / 2), 0],
                   axisY: [0, Float(w * artHeight / artWidth / 2)], alpha: Float(alpha), color: rgb(0xffdaa7))
        ])]
    }

    // MARK: Dream worlds

    /// `arrival` is when the ring begins to gather, on the same clock as `t`.
    private func dream(at t: TimeInterval, arrival: TimeInterval, visibility: Farewell.Visibility,
                       isRescue: Bool) -> [Brushstroke] {
        guard t >= arrival else { return [] }
        let elapsed = max(0, t - arrival - Formation.total)
        let breath = Breath.state(at: elapsed).level
        let formed = Formation.progress(at: t, start: arrival)

        var strokes = ring(at: t, elapsed: elapsed, gathering: formed.ring, release: visibility.ringRelease, isRescue: isRescue)
        let easel = Easel(x: width / 2, y: height * (0.5 - 0.065))
        if formed.body < 1 {
            strokes += gatheringSleeper(formed.body, easel: easel)
        } else {
            strokes += sleeper(at: elapsed, breath: breath, alpha: visibility.body, release: visibility.bodyRelease, easel: easel)
        }
        strokes += lamp(breath: breath, alpha: visibility.lamp * ease((formed.body - 0.1) / 0.9), easel: easel)
        return strokes
    }

    /// The breathing ring of stars. A soft wave from left to right uncovers it, and later takes it away.
    private func ring(at t: TimeInterval, elapsed: TimeInterval, gathering: Double, release: Double,
                      isRescue: Bool) -> [Brushstroke] {
        guard gathering > 0, release < 1 else { return [] }
        let isGathering = gathering < 1, isMoving = isGathering || release > 0
        let sky = isGathering ? gathering : 1 - release
        var strokes = [Brushstroke(ink: .fill, sprites: [
            .cover(size, color: rgb(0x0b0a17), alpha: sky * (isRescue ? 0.55 : 1))
        ])]

        let feather = max(34, width * 0.16), tail = max(42, width * 0.19)
        let progress = isGathering ? gathering : release
        let front = -feather + (width + 2 * feather + (isGathering ? 0 : tail)) * progress
        let direction = isGathering ? 1.0 : -1

        // The clouds are drawn for a square and stretched to the screen after turning.
        let swell = 1 + 0.046 * (reduceMotion ? 0 : Breath.state(at: elapsed).level)
        for (index, picture) in [Picture.cloudA, .cloudB].enumerated() {
            let turn = reduceMotion ? 0 : (index == 0 ? -1 : 1) * t * 0.004
            var cloud = Easel(x: width / 2, y: height / 2).scaled(width / 1000, height / 1000).turned(turn).scaled(swell)
                .image(-560, -560, 1120, 1120, alpha: (index == 0 ? 0.95 : 0.65) * (isRescue ? 0.57 : 1))
            cloud.shape = [Float(front), Float(feather), Float(direction), 0]
            strokes.append(Brushstroke(ink: isMoving ? .sweptPicture(picture) : .picture(picture), sprites: [cloud]))
        }
        if isMoving, !reduceMotion {
            for index in 0..<2 {
                var motion = Motion()
                motion.middle = SIMD2(Float(width / 2), Float(height / 2))
                motion.stretch = SIMD2(Float(width / 1000 * swell), Float(height / 1000 * swell))
                motion.front = Float(front - width / 2)
                motion.feather = Float(feather)
                motion.tail = Float(tail)
                motion.direction = Float(direction)
                motion.turn = Float((index == 0 ? -1 : 1) * t * 0.004)
                motion.size = Float(short / 850)
                motion.alpha = isRescue ? 0.46 : 0.76
                strokes.append(Brushstroke(ink: .ring(index), motion: motion))
            }
        }
        strokes.append(fairies(at: t, elapsed: elapsed) { x in
            guard isMoving else { return (1, 0) }
            if isGathering {
                let shown = ease((front - x + feather) / (2 * feather))
                return (shown, -(1 - shown))
            }
            let gone = ease((front - x + feather) / (feather + tail))
            return (1 - gone, gone)
        })
        return strokes
    }

    /// Larger lights that wander across the whole sky. `wave` gives the strength of a light at a
    /// horizontal position, and how far it has been carried off: below zero while it is still arriving.
    private func fairies(at t: TimeInterval, elapsed: TimeInterval,
                         wave: (Double) -> (strength: Double, drift: Double)) -> Brushstroke {
        let travel = reduceMotion ? 0 : t
        var lights: [Sprite] = []
        lights.reserveCapacity(240)
        for i in 0..<138 {
            let n = Double(i)
            let u = (n * 0.618034).truncatingRemainder(dividingBy: 1)
            let v = (n * 0.41421356 + 0.16).truncatingRemainder(dividingBy: 1)
            let q = n * 2.37, r = pow((n * 0.73205).truncatingRemainder(dividingBy: 1), 3)
            let way = q.truncatingRemainder(dividingBy: 5) > 2 ? 1.0 : -1
            let lap = (u + travel * (0.004 + 0.01 * r) * way + 0.1) / 1.2
            var x = width * ((lap - lap.rounded(.down)) * 1.2 - 0.1)
            var y = height * (v + 0.045 * sin(travel * 0.074 + q))

            let beat = Breath.state(at: elapsed + 0.45 * sin(q)).level
            var strength = 0.68 * (0.17 + 0.6 * beat) * (0.54 + 0.46 * r) * (0.84 + 0.16 * cos(q + t * 0.36))
            var radius = (2.8 + 10 * r) * (reduceMotion ? 1 : 0.78 + 0.51 * beat)
            let moment = wave(x), drift = moment.drift
            strength *= moment.strength
            guard strength > 0.002 else { continue }
            if drift != 0, !reduceMotion {
                let isArriving = drift < 0
                x += drift * (isArriving ? 9 + 13 * r : 14 + 18 * r)
                y -= drift * (isArriving ? 7 + 12 * r : 11 + 24 * r)
                radius *= isArriving ? 1 + 0.3 * drift : 1 - 0.37 * drift
            }
            let color: UInt32 = q.truncatingRemainder(dividingBy: 4) > 1 ? 0xffd388 : 0xc3bfff
            lights.append(.glow(x: x, y: y, radius: radius, alpha: strength, color: rgb(color)))
            if r > 0.36 {
                lights.append(.glow(x: x, y: y, radius: radius * 2.5, alpha: 0.15 * strength, color: rgb(0xf7a355)))
            }
        }
        return Brushstroke(ink: .brightGlow, sprites: lights)
    }

    /// The sleeper first appears as a soft constellation, then resolves into the living picture.
    private func gatheringSleeper(_ progress: Double, easel: Easel) -> [Brushstroke] {
        guard progress > 0 else { return [] }
        if reduceMotion { return sleeper(at: 0, breath: 0, alpha: ease(progress), release: 0, easel: easel) }
        let resolve = ease((progress - 0.51) / 0.49), appear = ease(progress / 0.25)
        var strokes: [Brushstroke] = []
        if resolve < 1 {
            var picture = easel.image(-width / 2, -height / 2, width, height, alpha: appear * (1 - resolve) * 0.26)
            picture.shape.x = Float(((1 - ease(progress)) * 5.5 + 0.2) / width)
            var motion = Motion()
            motion.middle = SIMD2<Float>(easel.origin)
            motion.progress = Float(progress)
            motion.alpha = Float(appear * (1 - resolve))
            strokes = [Brushstroke(ink: .softPicture(.arrival), sprites: [picture]),
                       Brushstroke(ink: .arrivalGrains, motion: motion)]
        }
        return strokes + sleeper(at: 0, breath: 0, alpha: resolve, release: 0, easel: easel)
    }

    /// The sleeper exactly as they arrive, in the middle of an otherwise empty picture.
    func arrivalPicture() -> [Brushstroke] {
        sleeper(at: 0, breath: 0, alpha: 1, release: 0, easel: Easel(x: width / 2, y: height / 2))
    }

    /// The world with its sleeper, whose blanket rises and falls. The lamp is separate and never moves.
    private func sleeper(at t: TimeInterval, breath: Double, alpha: Double, release: Double, easel: Easel) -> [Brushstroke] {
        guard alpha > 0 else { return [] }
        let swell = reduceMotion ? 0 : breath
        let drift = reduceMotion ? 0 : sin(t * 0.22) * short * 0.006
        let easel = easel.moved(0, drift - release * 9).scaled(1 + 0.045 * release)
        guard world != .cozyBed else {
            let bed = easel.scaled(bedScale)
            return [
                .picture(.bed, bed.image(-350, -195, 700, 390, alpha: alpha)),
                .picture(.quilt, bed.moved(0, 48).scaled(1, 1 + 0.105 * swell).image(-240, -168, 480, 240, alpha: alpha))
            ] + zeds(at: t, alpha: alpha, easel: bed.moved(-131, -59))
        }

        let sway = reduceMotion ? 0 : sin(t * 0.26)
        var place = easel.scaled(worldScale)
        if [.skyLantern, .treeOfStillness, .moonCradle].contains(world) { place = place.turned(sway * 0.026) }
        if world == .skyLantern { place = place.moved(0, -sway * 9) }
        let scenery = world == .dreamBubble ? place.scaled(1 + 0.035 * swell) : place
        let blanket = place.moved(0, 50).scaled(1, 1 + 0.115 * swell).moved(0, -50)
        var strokes: [Brushstroke] = [
            .picture(.scenery, scenery.image(-280, -240, 560, 480, alpha: alpha * (0.8 + 0.2 * swell))),
            .picture(.sleeper, place.image(-280, -240, 560, 480, alpha: alpha)),
            .picture(.blanket, blanket.image(-280, -240, 560, 480, alpha: alpha))
        ]
        strokes += zeds(at: t, alpha: alpha, easel: place.moved(-80, -45))
        if world == .skyLantern {
            let flame = place.glow(0, -94, radius: 110, alpha: alpha * (0.26 + 0.16 * swell), color: 0xff9223)
            strokes.append(Brushstroke(ink: .brightGlow, sprites: [flame]))
        }
        return strokes
    }

    private var bedScale: Double { min(width / 730, height / 630, 1.4) }
    private var worldScale: Double { min(width / 570, height / 620, 1.48) }

    /// The Zs rise only once the guided breaths are over.
    private func zeds(at t: TimeInterval, alpha: Double, easel: Easel) -> [Brushstroke] {
        let t = t - Breath.guided
        guard t >= 0 else { return [] }
        return (0..<3).compactMap { index in
            let n = Double(index), age = t - n * 2.7
            guard age >= 0 else { return nil }
            let life = reduceMotion ? (n + 0.5) / 3 : (age / 13).truncatingRemainder(dividingBy: 1)
            let presence = reduceMotion ? 0.72 : ease(life / 0.19) * ease((1 - life) / 0.18)
            let side = 24 + 34 * life
            return .picture(.zed, easel.moved(95 * life, -107 * life + 8 * sin(life * 5)).turned(-0.22 + 0.13 * sin(6 * life))
                .image(-side / 2, -side / 2, side, side, alpha: alpha * ease(t / 3) * presence * 0.83))
        }
    }

    /// A bedside lamp that glows a little brighter with each breath.
    private func lamp(breath: Double, alpha: Double, easel: Easel) -> [Brushstroke] {
        guard alpha > 0 else { return [] }
        let swell = reduceMotion ? 0 : breath
        var easel = easel.scaled(world == .cozyBed ? bedScale : worldScale).moved(world.lamp.x, world.lamp.y)
        if world != .cozyBed { easel = easel.scaled(0.65) }
        return [
            Brushstroke(ink: .brightGlow, sprites: [
                easel.glow(0, -6, radius: 90 + 12 * swell, alpha: alpha * 0.34, color: 0xff8f22),
                easel.glow(0, -8, radius: 40 + 4 * swell, alpha: alpha * 0.7, color: 0xffbc52)
            ]),
            Brushstroke(ink: .brightPicture(.lamp), sprites: [easel.image(-52, -48, 104, 130, alpha: alpha)]),
            Brushstroke(ink: .brightGlow, sprites: [
                easel.glow(0, -8, radius: 13, alpha: alpha * 0.75, color: 0xfff2bc),
                easel.glow(0, -8, radius: 4, alpha: alpha * 0.85, color: 0xfff9e6)
            ])
        ]
    }
}

private extension Brushstroke {
    static func picture(_ picture: Picture, _ sprite: Sprite) -> Brushstroke {
        Brushstroke(ink: .picture(picture), sprites: [sprite])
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

    func advance(by delta: TimeInterval, depth: Double, breath: Double) {
        let travel = max(0, depth - lastDepth) * 0.24
        lastDepth = depth

        let width = Double(size.width), height = Double(size.height)
        let centerX = width / 2
        let lift = min(width, height) * (0.14 + 0.055 * breath) * 0.18
        let centerY = height * (0.58 - 0.07 * depth) - lift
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
