import MetalKit
import SwiftUI
import UIKit

/// Hosts the Metal sky. Drawing and touches only: all decisions belong to `Session`.
struct NightCanvas: UIViewRepresentable {
    let session: Session
    let isPaused: Bool
    /// Any touch at the moon. It is what allows the music to begin.
    let onTouch: () -> Void

    func makeUIView(context: Context) -> NightMetalView { NightMetalView(session: session) }

    func updateUIView(_ view: NightMetalView, context: Context) {
        view.isPaused = isPaused
        view.onTouch = onTouch
    }
}

/// Matches `NightUniforms` in NightShaders.metal.
private struct NightUniforms {
    var resolution = SIMD2<Float>.zero
    var light = SIMD2<Float>.zero
    var viewport = SIMD2<Float>.zero
    var time: Float = 0
    var clock: Float = 0
    var fade: Float = 0
    var breath: Float = 0
    var depth: Float = 0
    var passage: Float = 0
    var scale: Float = 1
    var zoom: Float = 1
    var blur: Float = 0
    var unused: Float = 0
}

/// Lights that were sent to the GPU once and are drawn every frame.
private struct Swarm {
    let buffer: MTLBuffer
    let count: Int
}

private enum SwarmName: Hashable {
    case number(Int), phrases, arrival, ring(Int), streaks, figure, circle
}

/// Everything made of points, prepared away from the main thread.
private struct Artwork {
    let stardust = Stardust()
    let sleeper = WorldDust.sleeper()
    let blanket = WorldDust.blanket()
    let lamp = WorldDust.lamp()
    let numbers = (0...10).map { NumberCloud.grains(for: $0) }
    let rings: [[Grain]]
    let figure = Presence.shared.grains
    let clouds = Mist.clouds()

    init() { rings = stardust.loose.map(LooseCloud.grains) }
}

final class NightMetalView: MTKView, MTKViewDelegate {
    var onTouch: () -> Void = {}

    private let session: Session
    private let queue: MTLCommandQueue
    private let pipelines: NightPipelines
    private let starField = StarField()

    // Not "mask": UIView already has a property with that name.
    private var titleTexture: MTLTexture?
    private var cloudTexture: MTLTexture?
    private var lightTexture: MTLTexture?
    private var pictures: [Picture: MTLTexture] = [:]
    private var cueSizes: [Picture: CGSize] = [:]
    private var swarms: [SwarmName: Swarm] = [:]
    private var preparedSize = CGSize.zero
    private var requestedWorld: World?
    /// The world and size of the arrival picture.
    private var arrivalKey: (world: World, size: CGSize)?

    private var lastElapsed: TimeInterval?
    /// How strongly a press on the diamond is quieting the sky.
    private var hush = 0.0
    /// How far the stars have streamed past the moon.
    private var flight = 0.0
    private var diamondTouch: UITouch?

    init(session: Session) {
        // Every device that runs iOS 17 has Metal, and the shaders ship compiled in the
        // app, so a failure here is a broken build rather than something to recover from.
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { fatalError("Metal is unavailable") }
        self.session = session
        self.queue = queue
        pipelines = NightPipelines(device: device, library: library)
        super.init(frame: .zero, device: device)

        // Values are already sRGB-encoded: store them untouched and tag the layer as sRGB,
        // which is how a browser presents a WebGL canvas.
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        isOpaque = true
        preferredFramesPerSecond = 60
        isMultipleTouchEnabled = false
        delegate = self
        prepareArtwork()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Artwork

    /// The moon is ready for the first frame. Everything else is prepared while the viewer looks at it.
    private func prepareArtwork() {
        for (picture, name) in [(Picture.crescent, "Crescent"), (.eyelid, "Eyelid"), (.spark, "Spark")] {
            pictures[picture] = asset(named: name)
        }
        for (picture, word) in [(Picture.inhale, "I N H A L E"), (.exhale, "E X H A L E")] {
            let art = Lettering.cue(word)
            cueSizes[picture] = CGSize(width: art.size.width / 2, height: art.size.height / 2)
            pictures[picture] = art.makeTexture(device: device)
        }
        let phrases = PhraseCloud.phrases.map(Lettering.phrase)
        let span = PhraseCloud.phrases.joined().map(Lettering.phraseWidth).max() ?? 1
        Task { [weak self] in
            let artwork = await Task.detached(priority: .userInitiated) { Artwork() }.value
            self?.bake(artwork)
            let stars = await Task.detached(priority: .utility) {
                PhraseCloud.grains(coverage: phrases, span: Double(span))
            }.value
            self?.store(stars, as: .phrases)
        }
    }

    private func bake(_ artwork: Artwork) {
        let dust = artwork.stardust
        pictures[.cloudA] = bake(dust.clouds[0])
        pictures[.cloudB] = bake(dust.clouds[1])
        pictures[.quilt] = bake(dust.quilt)
        pictures[.zed] = bake(dust.zed)
        pictures[.sleeper] = bake(artwork.sleeper)
        pictures[.blanket] = bake(artwork.blanket)
        pictures[.lamp] = bake(artwork.lamp)

        // The head rests on the pillow at (-119, -11) from the middle of the 700 by 390 picture.
        let angle = Float(-0.28), reach = Float(36)
        let eyelid = Sprite(center: [231, 184], axisX: [cos(angle) * reach, sin(angle) * reach],
                            axisY: [-sin(angle) * reach, cos(angle) * reach], alpha: 1, color: .one)
        pictures[.bed] = bake(dust.bed, finishing: (pipelines.eyelid, eyelid))

        for (number, grains) in artwork.numbers.enumerated() { store(grains, as: .number(number)) }
        for (index, grains) in artwork.rings.enumerated() { store(grains, as: .ring(index)) }
        store(artwork.figure, as: .figure)
        cloudTexture = makeCloudTexture(artwork.clouds)
    }

    /// Artwork from the asset catalog, as premultiplied sRGB values that no one converts again.
    private func asset(named name: String) -> MTLTexture? {
        guard let image = UIImage(named: name)?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = image.width, height = image.height
        let layout = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: layout) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        guard let data = context.data, let texture = device?.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: context.bytesPerRow)
        makeMipmaps(of: texture)
        return texture
    }

    private func makeMipmaps(of texture: MTLTexture?) {
        guard let texture, let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
    }

    private func makeCloudTexture(_ clouds: [Float]) -> MTLTexture? {
        let side = 256, values = clouds.map { UInt16($0 * 65_535) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: side, height: side, mipmapped: false)
        let texture = device?.makeTexture(descriptor: descriptor)
        texture?.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: values,
                         bytesPerRow: side * MemoryLayout<UInt16>.stride)
        return texture
    }

    /// Paints the three skies and takes the letters of the title apart, all for this size of screen.
    private func prepareScenes(for size: CGSize) {
        store(Moon.flight(in: size), as: .streaks)
        let title = Lettering.title(width: size.width * contentScaleFactor, height: size.height * contentScaleFactor)
        pictures[.title] = title.makeTexture(device: device, mipmapped: true)
        makeMipmaps(of: pictures[.title])

        let width = Int(min(1050, 760 * size.width / size.height).rounded())
        let height = Int((CGFloat(width) * size.height / size.width).rounded())
        let letters = Lettering.title(width: CGFloat(width), height: CGFloat(height), zoom: session.reduceMotion ? 1 : 1.028).coverage
        Task { [weak self] in
            let grains = await Task.detached(priority: .utility) {
                TitleCloud.grains(coverage: letters, width: width, height: height)
            }.value
            guard let self, self.preparedSize == size else { return }
            self.store(grains, as: .circle)
        }
        Task { [weak self] in
            for picture in SkyPainting.pictures {
                let painting = await Task.detached(priority: .userInitiated) {
                    SkyPainting.strokes(for: picture, size: size)
                }.value
                guard let self, self.preparedSize == size else { return }
                self.pictures[picture] = self.bake(painting.strokes, size: size, density: painting.density)
            }
        }
    }

    /// Draws a scene once into a picture that fills the screen.
    private func bake(_ strokes: [Brushstroke], size: CGSize, density: Double) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: max(1, Int((Double(size.width) * density).rounded())),
            height: max(1, Int((Double(size.height) * density).rounded())), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device?.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: .clearing(texture)) else { return nil }
        var uniforms = NightUniforms()
        uniforms.viewport = [Float(size.width), Float(size.height)]
        uniforms.scale = Float(density)
        encoder.setUniforms(&uniforms)
        for stroke in strokes { paint(stroke, with: encoder) }
        encoder.endEncoding()
        commands.commit()
        return texture
    }

    private func store(_ grains: [Grain], as name: SwarmName) {
        guard !grains.isEmpty,
              let buffer = device?.makeBuffer(bytes: grains, length: MemoryLayout<Grain>.stride * grains.count) else { return }
        swarms[name] = Swarm(buffer: buffer, count: grains.count)
    }

    /// Prepares tonight's world as soon as it is known, long before it is needed.
    private func prepareWorld(for size: CGSize) {
        guard let world = session.world else {
            requestedWorld = nil
            return
        }
        if requestedWorld != world {
            requestedWorld = world
            pictures[.scenery] = nil
            if world != .cozyBed {
                Task { [weak self] in
                    let layer = await Task.detached(priority: .userInitiated) { WorldDust.scenery(of: world) }.value
                    guard let self, let layer, self.requestedWorld == world else { return }
                    self.pictures[.scenery] = self.bake(layer)
                }
            }
        }
        let isReady = world == .cozyBed ? pictures[.quilt] != nil : pictures[.scenery] != nil && pictures[.blanket] != nil
        if isReady, arrivalKey?.world != world || arrivalKey?.size != size { prepareArrival(of: world, size: size) }
    }

    /// Draws the sleeper once by themselves and takes the picture apart into points.
    private func prepareArrival(of world: World, size: CGSize) {
        arrivalKey = (world, size)
        pictures[.arrival] = nil
        swarms[.arrival] = nil
        let width = Int(size.width.rounded()), height = Int(size.height.rounded())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device?.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: .clearing(texture)) else { return }
        var uniforms = NightUniforms()
        uniforms.viewport = [Float(size.width), Float(size.height)]
        uniforms.scale = 1
        encoder.setUniforms(&uniforms)
        let scene = NightScene(size: size, reduceMotion: false, cueSizes: [:], world: world)
        for stroke in scene.arrivalPicture() { paint(stroke, with: encoder) }
        encoder.endEncoding()
        if let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
        }
        commands.addCompletedHandler { [weak self] _ in
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let grains = BodyCloud.grains(pixels: pixels, width: width, height: height)
            Task { @MainActor [weak self] in
                guard let self, self.arrivalKey?.world == world, self.arrivalKey?.size == size else { return }
                self.pictures[.arrival] = texture
                self.store(grains, as: .arrival)
            }
        }
        commands.commit()
    }

    /// Draws a point cloud once into a transparent picture.
    private func bake(_ layer: DustLayer,
                      finishing: (pipeline: MTLRenderPipelineState, sprite: Sprite)? = nil) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(layer.size.width * layer.density),
            height: Int(layer.size.height * layer.density), mipmapped: true)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device?.makeTexture(descriptor: descriptor),
              let commands = queue.makeCommandBuffer() else { return nil }

        var uniforms = NightUniforms()
        uniforms.viewport = [Float(layer.size.width), Float(layer.size.height)]
        uniforms.scale = Float(layer.density)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: .clearing(texture)) else { return nil }
        encoder.setUniforms(&uniforms)
        encoder.draw(layer.specks, with: pipelines.speck)
        encoder.draw(layer.dots, with: pipelines.pipeline(for: .dot))
        if let finishing { encoder.draw([finishing.sprite], with: finishing.pipeline) }
        encoder.endEncoding()

        if let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
        }
        commands.commit()
        return texture
    }

    private func prepare(for size: CGSize) {
        guard size != preparedSize, let device else { return }
        preparedSize = size
        starField.populate(for: size)
        // Three quarters of the screen's point size. That low resolution softens the edges of the light.
        titleTexture = Lettering.title(width: size.width * 0.75, height: max(256, size.height * 0.75)).makeTexture(device: device)
        prepareScenes(for: size)

        let scale = min(contentScaleFactor, 1.5)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: max(1, Int(size.width * scale)),
            height: max(1, Int(size.height * scale)), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        lightTexture = device.makeTexture(descriptor: descriptor)
    }

    // MARK: Frame

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        session.advance()
        let size = bounds.size
        guard size.width > 1, size.height > 1 else { return }
        prepare(for: size)
        prepareWorld(for: size)
        let moment = Moment(session)
        var uniforms = makeUniforms(for: size, at: moment)

        guard let titleTexture, let lightTexture, let commands = queue.makeCommandBuffer(),
              let screenPass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }

        // The light is the expensive part, so it only runs while it can be seen.
        let isLit = moment.showsPage && uniforms.fade > 0.006
        if isLit {
            let lightPass = MTLRenderPassDescriptor()
            lightPass.colorAttachments[0].texture = lightTexture
            lightPass.colorAttachments[0].loadAction = .dontCare
            lightPass.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: lightPass) else { return }
            encoder.setUniforms(&uniforms)
            encoder.setFragmentTexture(titleTexture, index: 0)
            encoder.drawQuad(pipelines.light)
            encoder.endEncoding()
        }

        guard let encoder = commands.makeRenderCommandEncoder(descriptor: screenPass) else { return }
        encoder.setUniforms(&uniforms)
        if session.stage != .dark {
            let scene = NightScene(size: size, reduceMotion: session.reduceMotion, cueSizes: cueSizes,
                                   world: session.world ?? .cozyBed)
            func paint(_ strokes: [Brushstroke]) { for stroke in strokes { self.paint(stroke, with: encoder) } }

            if moment.showsMoon {
                paint(scene.moon(at: session.reduceMotion ? 2 : Double(uniforms.clock), flight: flight, cover: moment.cover))
            }
            if moment.showsSky { paint(sky(in: scene, at: moment)) }
            if moment.showsPage {
                encoder.drawQuad(pipelines.space)
                encoder.draw(starField.sprites, with: pipelines.pipeline(for: .dot))
                if isLit {
                    encoder.setFragmentTexture(lightTexture, index: 0)
                    encoder.drawQuad(pipelines.composite)
                }
                if session.passage != nil {
                    if !session.reduceMotion { encoder.drawQuad(pipelines.motes, instances: 12) }
                    encoder.drawQuad(pipelines.dust, instances: 260)
                }
            }
            if moment.showsNight {
                if let rescueTime = session.rescueTime {
                    paint(scene.rescue(at: rescueTime, visibility: session.visibility))
                } else {
                    if let titleAge = session.titleAge { paint(scene.title(at: titleAge)) }
                    if let journeyTime = session.journeyTime { paint(scene.journey(at: journeyTime, visibility: session.visibility)) }
                }
                encoder.drawQuad(pipelines.finish)
            }
            if let mistAge = session.mistAge { paint(scene.mist(at: mistAge)) }
            paint(scene.violet(moment.violet))
            paint(scene.black(moment.showsMoon ? 0.68 * hush * (1 - moment.cover) : 0))
            paint(scene.black(session.wakeProgress.map { 1 - ease($0 / 0.86) } ?? 0))
        }
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    /// The living sky with its falling and saved lights.
    private func sky(in scene: NightScene, at moment: Moment) -> [Brushstroke] {
        let now = session.elapsed, age = session.dissolveAge ?? 0
        let dissolved = min(1, max(0, age / Dissolve.duration(reduceMotion: session.reduceMotion)))
        var strokes = scene.sky(at: moment.skyTime, figure: session.layout.figure(at: now), dissolved: dissolved)
        for trail in session.trails {
            strokes += scene.trail(from: trail.star, serial: trail.serial, age: now - trail.leftAt)
        }
        return strokes + scene.savedLights(session.savedLights.map { ($0.star, now - $0.leftAt) },
                                           opacity: Dissolve.savedLightOpacity(at: age))
    }

    /// Artwork may still be settling if the viewer arrives within moments of launch. It is skipped until then.
    private func paint(_ stroke: Brushstroke, with encoder: MTLRenderCommandEncoder) {
        let pipeline = pipelines.pipeline(for: stroke.ink)
        let swarm: Swarm?
        switch stroke.ink {
        case .picture(let picture), .brightPicture(let picture), .sweptPicture(let picture),
             .softPicture(let picture), .softLettering(let picture):
            guard let texture = pictures[picture] else { return }
            encoder.setFragmentTexture(texture, index: 0)
            return encoder.draw(stroke.sprites, with: pipeline)
        case .glints:
            guard let texture = pictures[.crescent] else { return }
            encoder.setFragmentTexture(texture, index: 0)
            return encoder.draw(stroke.sprites, with: pipeline)
        case .mist:
            guard let cloudTexture else { return }
            encoder.setFragmentTexture(cloudTexture, index: 0)
            return encoder.draw(stroke.sprites, with: pipeline)
        case .number(let value): swarm = swarms[.number(value)]
        case .phraseGrains, .phraseLights: swarm = swarms[.phrases]
        case .arrivalGrains: swarm = swarms[.arrival]
        case .ring(let index): swarm = swarms[.ring(index)]
        case .streaks: swarm = swarms[.streaks]
        case .figure: swarm = swarms[.figure]
        case .circle: swarm = swarms[.circle]
        default: return encoder.draw(stroke.sprites, with: pipeline)
        }
        guard let swarm else { return }
        var motion = stroke.motion
        encoder.setVertexBuffer(swarm.buffer, offset: 0, index: 1)
        encoder.setVertexBytes(&motion, length: MemoryLayout<Motion>.stride, index: 2)
        // Every star in the stream is drawn as two strokes.
        encoder.drawQuad(pipeline, instances: stroke.ink == .streaks ? swarm.count * 2 : swarm.count)
    }

    /// Which scenes are on screen, and how much of the violet is between them.
    private struct Moment {
        var showsMoon = false
        var showsSky = false
        /// The star field and the light behind the title.
        var showsPage = false
        /// Everything from the title to the last lamp.
        var showsNight = false
        /// How far the moon has sunk into the violet.
        var cover = 0.0
        var violet = 0.0
        var skyTime = 0.0

        @MainActor
        init(_ session: Session) {
            let reduceMotion = session.reduceMotion, crossing = session.crossing
            let swap = Crossing.swap(reduceMotion: reduceMotion)
            showsMoon = session.stage != .dark && (crossing ?? 0) < swap && session.journeyTime == nil
            if showsMoon {
                cover = crossing.map { Crossing.cover(at: $0, reduceMotion: reduceMotion) } ?? 0
                violet = cover
                return
            }
            if let crossing { violet = 1 - Crossing.reveal(at: crossing, reduceMotion: reduceMotion) }
            if let rescueTime = session.rescueTime {
                showsNight = true
                showsPage = rescueTime < Rescue.titleGone
            } else if let titleAge = session.titleAge, titleAge >= 0 {
                showsNight = true
                showsPage = (session.journeyTime ?? 0) < Journey.fieldGone
            } else {
                showsSky = true
                skyTime = max(0, (session.passage ?? 0) - swap)
            }
        }
    }

    private func makeUniforms(for size: CGSize, at moment: Moment) -> NightUniforms {
        let t = LaunchOptions.entranceTime ?? session.elapsed
        let delta = min(0.06, max(0, t - (lastElapsed ?? t)))
        lastElapsed = t
        // The first frame at a held moment shows the stars where they would be by then.
        if LaunchOptions.entranceTime != nil { flight = t }

        // Follow a growing press exactly, then let the light return softly.
        let pressure = session.pressure(at: CACurrentMediaTime())
        hush = pressure >= hush ? pressure : max(pressure, hush * exp(-delta / 0.45))
        flight += delta * (1 - 0.83 * moment.cover) * (1 - 0.8 * hush)

        var uniforms = NightUniforms()
        uniforms.resolution = [Float(lightTexture?.width ?? 1), Float(lightTexture?.height ?? 1)]
        uniforms.viewport = [Float(size.width), Float(size.height)]
        uniforms.light = [Float(0.5 + sin(t * 0.38) * 0.14), Float(0.52 + cos(t * 0.28) * 0.07)]
        uniforms.time = Float(t.truncatingRemainder(dividingBy: 1))
        uniforms.clock = Float(t)
        uniforms.scale = Float(contentScaleFactor)
        uniforms.passage = Float(session.passage ?? 0)

        let breath = 0.5 - 0.5 * cos(t / 10 * 2 * Double.pi), depth = session.depth
        uniforms.breath = Float(breath)
        uniforms.depth = Float(depth)
        if let titleAge = session.titleAge, titleAge >= 0 {
            let look = Title.look(at: titleAge, reduceMotion: session.reduceMotion)
            uniforms.fade = Float(look.light)
            uniforms.zoom = Float(look.scale)
            uniforms.blur = Float(look.blur)
        }
        if moment.showsPage { starField.advance(by: delta, depth: depth, breath: breath) }
        return uniforms
    }

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        window?.endEditing(true)
        guard session.stage == .entrance, diamondTouch == nil, let touch = touches.first else { return }
        onTouch()
        guard Moon.touchArea(in: bounds.size).contains(touch.location(in: self)) else { return }
        diamondTouch = touch
        session.pressBegan(at: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        if touch === diamondTouch, !Moon.touchArea(in: bounds.size).insetBy(dx: -24, dy: -24).contains(point) {
            diamondTouch = nil
            session.pressCancelled()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = diamondTouch, touches.contains(touch) {
            diamondTouch = nil
            session.pressEnded(at: touch.timestamp)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        diamondTouch = nil
        session.pressCancelled()
    }
}

// MARK: - Pipelines

private final class NightPipelines {
    let light, space, composite, motes, dust, finish: MTLRenderPipelineState
    let speck, eyelid: MTLRenderPipelineState
    private let inks: [Ink: MTLRenderPipelineState]
    private let lettering, softLettering, picture, brightPicture, sweptPicture, softPicture: MTLRenderPipelineState
    private let number, phraseGrains, phraseLights, arrival, ring, streaks, figure, circle: MTLRenderPipelineState

    private enum Blend { case none, over, add, screen }

    init(device: MTLDevice, library: MTLLibrary) {
        func make(_ fragment: String, vertex: String = "spriteVertex", blend: Blend = .over) -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            if let target = descriptor.colorAttachments[0] {
                target.pixelFormat = .bgra8Unorm
                // Every layer outputs premultiplied color.
                target.isBlendingEnabled = blend != .none
                target.sourceRGBBlendFactor = .one
                target.sourceAlphaBlendFactor = .one
                if blend == .screen { target.sourceRGBBlendFactor = .oneMinusDestinationColor }
                let keepsAll = blend == .add || blend == .screen
                target.destinationRGBBlendFactor = keepsAll ? .one : .oneMinusSourceAlpha
                target.destinationAlphaBlendFactor = keepsAll ? .one : .oneMinusSourceAlpha
            }
            do { return try device.makeRenderPipelineState(descriptor: descriptor) } catch {
                fatalError("Pipeline \(fragment): \(error)")
            }
        }

        light = make("entranceLight", vertex: "entranceVertex", blend: .none)
        space = make("entranceSpace", vertex: "entranceVertex")
        composite = make("entranceComposite", vertex: "entranceVertex")
        finish = make("entranceFinish", vertex: "entranceVertex")
        motes = make("moteFragment", vertex: "moteVertex")
        dust = make("dotFragment", vertex: "dustVertex")
        eyelid = make("eyelidFragment")
        picture = make("pictureFragment")
        brightPicture = make("pictureFragment", blend: .add)
        sweptPicture = make("sweptPictureFragment")
        softPicture = make("softPictureFragment")
        lettering = make("letteringFragment")
        softLettering = make("softLetteringFragment")
        number = make("dotFragment", vertex: "numberVertex", blend: .add)
        phraseGrains = make("speckFragment", vertex: "phraseGrainVertex", blend: .add)
        phraseLights = make("phraseLightFragment", vertex: "phraseLightVertex", blend: .add)
        arrival = make("dotFragment", vertex: "arrivalVertex")
        ring = make("dotFragment", vertex: "ringVertex", blend: .add)
        streaks = make("streakFragment", vertex: "streakVertex", blend: .add)
        figure = make("speckFragment", vertex: "figureVertex", blend: .add)
        circle = make("speckFragment", vertex: "circleVertex", blend: .add)
        let speck = make("speckFragment")
        self.speck = speck
        inks = [
            .fill: make("fillFragment"), .speck: speck, .dot: make("dotFragment"), .glow: make("glowFragment"),
            .brightDot: make("dotFragment", blend: .add), .brightGlow: make("glowFragment", blend: .add),
            .brightWave: make("waveFragment", blend: .add), .brightStar: make("starFragment", blend: .add),
            .brightSpeck: make("speckFragment", blend: .add), .bloom: make("bloomFragment"),
            .brightBloom: make("bloomFragment", blend: .add), .brightRing: make("ringFragment", blend: .add),
            .brightCurtain: make("curtainFragment", blend: .add), .moonDepth: make("moonDepthFragment"),
            .violet: make("violetFragment"), .mist: make("mistFragment"),
            .glints: make("glintsFragment", blend: .screen), .circleGlow: make("circleGlowFragment", blend: .add)
        ]
    }

    func pipeline(for ink: Ink) -> MTLRenderPipelineState {
        switch ink {
        case .picture(.inhale), .picture(.exhale), .picture(.title): lettering
        case .softLettering: softLettering
        case .picture: picture
        case .brightPicture: brightPicture
        case .sweptPicture: sweptPicture
        case .softPicture: softPicture
        case .number: number
        case .phraseGrains: phraseGrains
        case .phraseLights: phraseLights
        case .arrivalGrains: arrival
        case .ring: ring
        case .streaks: streaks
        case .figure: figure
        case .circle: circle
        default: inks[ink] ?? speck
        }
    }
}

private extension MTLRenderPassDescriptor {
    /// Starts from a fully transparent picture.
    static func clearing(_ texture: MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        return pass
    }
}

private extension MTLRenderCommandEncoder {
    func setUniforms(_ uniforms: inout NightUniforms) {
        setVertexBytes(&uniforms, length: MemoryLayout<NightUniforms>.stride, index: 0)
        setFragmentBytes(&uniforms, length: MemoryLayout<NightUniforms>.stride, index: 0)
    }

    func drawQuad(_ pipeline: MTLRenderPipelineState, instances: Int = 1) {
        setRenderPipelineState(pipeline)
        drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances)
    }

    func draw(_ sprites: [Sprite], with pipeline: MTLRenderPipelineState) {
        guard !sprites.isEmpty else { return }
        let length = MemoryLayout<Sprite>.stride * sprites.count
        if length <= 4096 {
            setVertexBytes(sprites, length: length, index: 1)
        } else {
            guard let buffer = device.makeBuffer(bytes: sprites, length: length) else { return }
            setVertexBuffer(buffer, offset: 0, index: 1)
        }
        drawQuad(pipeline, instances: sprites.count)
    }
}

// MARK: - Lettering

/// White text on black, ready to become a coverage texture.
private struct Lettering {
    let size: CGSize
    private let context: CGContext

    private init?(width: Int, height: Int) {
        guard let context = CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8,
                                      bytesPerRow: max(1, width), space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        self.context = context
        size = CGSize(width: width, height: height)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
    }

    private static func canvas(width: Int, height: Int) -> Lettering {
        guard let lettering = Lettering(width: width, height: height) else {
            fatalError("Could not create a \(width) by \(height) bitmap")
        }
        return lettering
    }

    private static func advance(_ text: String, _ font: UIFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    /// Draws text with its middle on a line, as canvas textBaseline "middle" does.
    private func draw(_ text: String, font: UIFont, x: CGFloat, middle: CGFloat) {
        UIGraphicsPushContext(context)
        let baseline = middle + (font.ascender + font.descender) / 2
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white])
            .draw(at: CGPoint(x: x, y: baseline - font.ascender))
        UIGraphicsPopContext()
    }

    /// "Falling into Sleep", placed as on the whole screen, in a picture of any resolution.
    static func title(width: CGFloat, height: CGFloat, zoom: CGFloat = 1) -> Lettering {
        let art = canvas(width: Int(width), height: Int(height)), context = art.context
        let falling = TitleWord.falling, into = TitleWord.into, sleep = TitleWord.sleep
        let small = 0.72, smaller = 0.6, gap = 140.0
        let line = falling.advance * small + into.advance * smaller + gap
        let size = min(art.size.width * 0.83 / CGFloat(max(sleep.advance, line)), art.size.height / 2470)

        context.translateBy(x: art.size.width / 2, y: art.size.height / 2)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: 0, y: art.size.height * 0.02)
        context.scaleBy(x: size, y: size)
        context.setFillColor(gray: 1, alpha: 1)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(13)
        context.setLineJoin(.round)
        func draw(_ word: TitleWord, x: Double, y: Double, scale: Double) {
            context.saveGState()
            context.translateBy(x: CGFloat(x), y: CGFloat(y))
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            for stroke in Outline(word.path).strokes {
                context.addLines(between: stroke.map { CGPoint(x: $0.x, y: $0.y) })
                context.closePath()
            }
            context.drawPath(using: .fillStroke)
            context.restoreGState()
        }
        draw(falling, x: -line / 2, y: -310, scale: small)
        draw(into, x: -line / 2 + falling.advance * small + gap, y: -310, scale: smaller)
        draw(sleep, x: -sleep.advance / 2, y: 540, scale: 1)
        return art
    }

    /// One byte per pixel from the top left.
    var coverage: [UInt8] {
        guard let data = context.data else { return [] }
        return (0..<context.height).flatMap { row in
            UnsafeRawBufferPointer(start: data + row * context.bytesPerRow, count: context.width)
        }
    }

    /// A breathing cue, prepared at twice the prototype's size so it stays soft but clear up close.
    static func cue(_ text: String) -> Lettering {
        let font = UIFont.monospacedSystemFont(ofSize: 156, weight: .light)
        let width = advance(text, font)
        let art = canvas(width: Int(width.rounded(.up)) + 96, height: 296)
        art.draw(text, font: font, x: (art.size.width - width) / 2, middle: 148)
        return art
    }

    private static let phraseFont = UIFont(name: "Arial-BoldMT", size: 112) ?? .systemFont(ofSize: 112, weight: .bold)

    static func phraseWidth(_ line: String) -> CGFloat { advance(line, phraseFont) }

    /// Two centered lines, as one byte of coverage per pixel from the top left.
    static func phrase(_ lines: [String]) -> [UInt8] {
        let art = canvas(width: PhraseCloud.width, height: PhraseCloud.height)
        for (index, line) in lines.enumerated() {
            let middle = art.size.height / 2 + (CGFloat(index) - CGFloat(lines.count - 1) / 2) * 116
            art.draw(line, font: phraseFont, x: (art.size.width - phraseWidth(line)) / 2, middle: middle)
        }
        return art.coverage
    }

    func makeTexture(device: MTLDevice?, mipmapped: Bool = false) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: context.width, height: context.height, mipmapped: mipmapped)
        guard let data = context.data, let texture = device?.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, context.width, context.height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }
}
