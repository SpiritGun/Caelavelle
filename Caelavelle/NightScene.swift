import Foundation

/// A picture prepared once and drawn many times.
enum Picture: Hashable, CaseIterable {
    case cloudA, cloudB, bed, quilt, zed, scenery, sleeper, blanket, lamp, inhale, exhale
    /// The whole sleeper and their surroundings as they look when they arrive.
    case arrival
}

/// How a group of sprites is painted.
enum Ink: Hashable {
    case fill, speck, dot, glow
    /// Like `dot` and `glow`, but adding light.
    case brightDot, brightGlow
    case picture(Picture), brightPicture(Picture)
    /// Cut away along a soft wave: the shape holds its position, its width and its direction.
    case sweptPicture(Picture)
    /// Out of focus: the shape holds the radius as a share of the picture.
    case softPicture(Picture)
    /// Swarms that the GPU moves by itself.
    case number(Int), phraseGrains, phraseLights, arrivalGrains, ring(Int)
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

/// Composes everything in front of the title and the star field, back to front.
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

    func rescue(at t: TimeInterval, shade: Double, visibility: Farewell.Visibility = .init()) -> [Brushstroke] {
        let black = shade + (1 - shade) * ease(t / Rescue.titleGone)
        return [Brushstroke(ink: .fill, sprites: [.cover(size, color: rgb(0), alpha: black)])]
            + dream(at: t, arrival: Rescue.arrival, visibility: visibility, isRescue: true)
    }

    // MARK: Descent

    func journey(at t: TimeInterval, visibility: Farewell.Visibility = .init()) -> [Brushstroke] {
        guard t >= 0 else { return [] }
        if let numeral = Journey.numeral(at: t) {
            let p = numeral.progress
            let scale = reduceMotion ? 0.27 : Journey.numeralScale(at: p)
            let alpha = 0.92 * ease(p / 0.2) * (1 - ease((p - 0.8) / 0.2))
            return [number(numeral.value, scale: scale, alpha: alpha, progress: p)]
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

    private func number(_ value: Int, scale: Double, alpha: Double, progress: Double) -> Brushstroke {
        var motion = Motion()
        motion.middle = SIMD2(Float(width / 2), Float(height / 2))
        motion.size = Float(short * scale / 100)
        motion.alpha = Float(alpha)
        motion.progress = Float(progress)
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
