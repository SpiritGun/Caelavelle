import MetalKit
import SwiftUI
import UIKit

/// Hosts the Metal sky. Drawing and touches only: all decisions belong to `Session`.
struct NightCanvas: UIViewRepresentable {
    let session: Session
    let isPaused: Bool
    /// Any touch at the entrance. It is what allows the music to begin.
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
    var camera = SIMD2<Float>.zero
    var time: Float = 0
    var clock: Float = 0
    var fade: Float = 1
    var hold: Float = 0
    var breath: Float = 0
    var depth: Float = 0
    var passage: Float = 0
    var scale: Float = 1
    var zoom: Float = 1
    var blur: Float = 0
    var dark: Float = 0
    var strands: Float = 1
}

/// Lights that were sent to the GPU once and are drawn every frame.
private struct Swarm {
    let buffer: MTLBuffer
    let count: Int
}

private enum SwarmName: Hashable {
    case number(Int), phrases, arrival, ring(Int)
}

/// Everything made of points, prepared away from the main thread.
private struct Artwork {
    let stardust = Stardust()
    let sleeper = WorldDust.sleeper()
    let blanket = WorldDust.blanket()
    let lamp = WorldDust.lamp()
    let numbers = (0...10).map { NumberCloud.grains(for: $0) }
    let rings: [[Grain]]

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
    private var lightTexture: MTLTexture?
    private var pictures: [Picture: MTLTexture] = [:]
    private var cueSizes: [Picture: CGSize] = [:]
    private var swarms: [SwarmName: Swarm] = [:]
    private var preparedSize = CGSize.zero
    private var requestedWorld: World?
    /// The world and size of the arrival picture.
    private var arrivalKey: (world: World, size: CGSize)?

    private var lastElapsed: TimeInterval?
    private var veil = 0.0
    private var camera = CGPoint.zero
    private var cameraTarget = CGPoint.zero
    private var titleTouch: UITouch?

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

    /// Prepares everything the descent needs while the viewer is still at the entrance.
    private func prepareArtwork() {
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
        titleTexture = Lettering.title(for: size).makeTexture(device: device)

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
        var uniforms = makeUniforms(for: size)

        guard let titleTexture, let lightTexture, let commands = queue.makeCommandBuffer(),
              let screenPass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }

        let journeyTime = session.journeyTime
        let isBlack = session.stage == .dark
        let isCovered = isBlack || (session.rescueTime ?? 0) >= Rescue.titleGone || (journeyTime ?? 0) >= Journey.fieldGone
        let titleVisible = !isCovered && uniforms.fade > 0.006
        let spaceVisible = !isCovered && uniforms.fade < 1

        // The light is the expensive part, so it stops as soon as the title has gone.
        if titleVisible {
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
        if spaceVisible {
            encoder.drawQuad(pipelines.space)
            encoder.draw(starField.sprites, with: pipelines.pipeline(for: .dot))
        }
        if titleVisible {
            encoder.setFragmentTexture(lightTexture, index: 0)
            encoder.drawQuad(pipelines.composite)
        }
        if session.passage != nil, !isCovered {
            if !session.reduceMotion { encoder.drawQuad(pipelines.motes, instances: 12) }
            encoder.drawQuad(pipelines.dust, instances: 260)
        }
        if !isBlack { paint(size: size, journeyTime: journeyTime, with: encoder) }
        encoder.drawQuad(pipelines.finish)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    private func paint(size: CGSize, journeyTime: TimeInterval?, with encoder: MTLRenderCommandEncoder) {
        let scene = NightScene(size: size, reduceMotion: session.reduceMotion, cueSizes: cueSizes,
                               world: session.world ?? .cozyBed)
        let now = session.elapsed
        var strokes: [Brushstroke] = []
        for trail in session.trails {
            strokes += scene.trail(from: trail.star, serial: trail.serial, age: now - trail.leftAt)
        }
        if let age = session.dissolveAge, let home = session.orbHome {
            let glow = Orb.glow(at: now, reduceMotion: session.reduceMotion)
            strokes += scene.dissolve(at: age, orb: Orb.place(home: home, glow: glow, dissolve: age, in: size,
                                                              reduceMotion: session.reduceMotion))
        }
        if let rescueTime = session.rescueTime {
            strokes += scene.rescue(at: rescueTime, shade: session.rescueShade, visibility: session.visibility)
        } else if let journeyTime {
            strokes += scene.journey(at: journeyTime, visibility: session.visibility)
        }
        for stroke in strokes { paint(stroke, with: encoder) }
    }

    /// Artwork may still be settling if the viewer arrives within moments of launch. It is skipped until then.
    private func paint(_ stroke: Brushstroke, with encoder: MTLRenderCommandEncoder) {
        let pipeline = pipelines.pipeline(for: stroke.ink)
        let swarm: Swarm?
        switch stroke.ink {
        case .picture(let picture), .brightPicture(let picture), .sweptPicture(let picture), .softPicture(let picture):
            guard let texture = pictures[picture] else { return }
            encoder.setFragmentTexture(texture, index: 0)
            return encoder.draw(stroke.sprites, with: pipeline)
        case .fill, .speck, .dot, .glow, .brightDot, .brightGlow, .brightWave, .brightStar:
            return encoder.draw(stroke.sprites, with: pipeline)
        case .tethers, .tetherLights:
            var motion = stroke.motion
            encoder.setVertexBytes(&motion, length: MemoryLayout<Motion>.stride, index: 2)
            return stroke.ink == .tethers ? encoder.drawQuad(pipeline, vertices: 170, instances: 6)
                : encoder.drawQuad(pipeline, instances: 132)
        case .number(let value): swarm = swarms[.number(value)]
        case .dissolvingNumber: swarm = swarms[.number(10)]
        case .phraseGrains, .phraseLights: swarm = swarms[.phrases]
        case .arrivalGrains: swarm = swarms[.arrival]
        case .ring(let index): swarm = swarms[.ring(index)]
        }
        guard let swarm else { return }
        var motion = stroke.motion
        encoder.setVertexBuffer(swarm.buffer, offset: 0, index: 1)
        encoder.setVertexBytes(&motion, length: MemoryLayout<Motion>.stride, index: 2)
        encoder.drawQuad(pipeline, instances: swarm.count)
    }

    private func makeUniforms(for size: CGSize) -> NightUniforms {
        let t = LaunchOptions.entranceTime ?? session.elapsed
        let delta = min(0.1, max(0, t - (lastElapsed ?? t)))
        lastElapsed = t

        // Follow a growing press exactly, then let the light return softly. The rescue
        // carries on from the same darkness itself.
        let pressure = session.pressure(at: CACurrentMediaTime())
        veil = pressure >= veil ? pressure : max(pressure, veil * exp(-delta / 0.45))
        if session.stage == .rescue { veil = 0 }

        // The prototype eases the camera by 3.5% per frame at 60 fps.
        if session.stage == .waking { cameraTarget = .zero }
        let follow = CGFloat(1 - pow(1 - 0.035, delta * 60))
        camera.x += (cameraTarget.x - camera.x) * follow
        camera.y += (cameraTarget.y - camera.y) * follow

        var uniforms = NightUniforms()
        uniforms.resolution = [Float(lightTexture?.width ?? 1), Float(lightTexture?.height ?? 1)]
        uniforms.viewport = [Float(size.width), Float(size.height)]
        let leanX = Double(camera.x / size.width) * 0.85
        let leanY = Double(camera.y / size.height) * 0.65
        let lightX = 0.5 + sin(t * 0.38) * 0.14 - leanX
        let lightY = 0.52 + cos(t * 0.28) * 0.07 + leanY
        uniforms.light = [Float(lightX), Float(lightY)]
        uniforms.camera = [Float(camera.x), Float(camera.y)]
        uniforms.time = Float(t.truncatingRemainder(dividingBy: 1))
        uniforms.clock = Float(t)
        uniforms.scale = Float(contentScaleFactor)
        uniforms.hold = Float(0.68 * veil)

        let breath = 0.5 - 0.5 * cos(t / 10 * 2 * Double.pi)
        let depth = session.depth
        uniforms.breath = Float(breath)
        uniforms.depth = Float(depth)
        uniforms.fade = Float(session.titleFade)
        uniforms.passage = Float(session.passage ?? 0)
        if let progress = session.wakeProgress {
            uniforms.dark = Float(1 - ease(progress / 0.86))
            if !session.reduceMotion {
                uniforms.zoom = Float(1 + 0.22 * (1 - progress))
                uniforms.blur = Float(11 * (1 - progress) * (1 - progress))
            }
        }
        if session.stage == .dark { uniforms.dark = 1 }
        if session.stage == .journey || session.dissolveAge != nil { uniforms.strands = 0 }

        starField.advance(by: delta * (1 - 0.96 * veil), depth: depth, breath: breath, camera: camera)
        return uniforms
    }

    // MARK: Touch

    /// The same generous area around the word as the prototype.
    private var titleZone: CGRect {
        let zone = CGSize(width: bounds.width * 0.96, height: min(min(bounds.width, bounds.height) * 0.58, 420))
        return CGRect(x: bounds.midX - zone.width / 2, y: bounds.midY - zone.height / 2,
                      width: zone.width, height: zone.height)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        window?.endEditing(true)
        guard session.stage == .entrance, titleTouch == nil, let touch = touches.first else { return }
        onTouch()
        guard titleZone.contains(touch.location(in: self)) else { return }
        titleTouch = touch
        session.pressBegan(at: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        // The light leans away from a moving finger, as it does from the pointer.
        if !session.reduceMotion {
            cameraTarget = CGPoint(x: (point.x / bounds.width - 0.5) * 44, y: (point.y / bounds.height - 0.5) * 28)
        }
        if touch === titleTouch, !titleZone.insetBy(dx: -24, dy: -24).contains(point) {
            titleTouch = nil
            session.pressCancelled()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = titleTouch, touches.contains(touch) {
            titleTouch = nil
            session.pressEnded(at: touch.timestamp)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        titleTouch = nil
        session.pressCancelled()
    }
}

// MARK: - Pipelines

private final class NightPipelines {
    let light, space, composite, motes, dust, finish: MTLRenderPipelineState
    let speck, eyelid: MTLRenderPipelineState
    private let inks: [Ink: MTLRenderPipelineState]
    private let lettering, picture, brightPicture, sweptPicture, softPicture: MTLRenderPipelineState
    private let number, phraseGrains, phraseLights, arrival, ring, tethers, tetherLights, dissolvingNumber: MTLRenderPipelineState

    private enum Blend { case none, over, add }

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
                target.destinationRGBBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                target.destinationAlphaBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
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
        number = make("dotFragment", vertex: "numberVertex", blend: .add)
        phraseGrains = make("speckFragment", vertex: "phraseGrainVertex", blend: .add)
        phraseLights = make("phraseLightFragment", vertex: "phraseLightVertex", blend: .add)
        arrival = make("dotFragment", vertex: "arrivalVertex")
        ring = make("dotFragment", vertex: "ringVertex", blend: .add)
        tethers = make("tetherFragment", vertex: "tetherVertex", blend: .add)
        tetherLights = make("dotFragment", vertex: "tetherLightVertex", blend: .add)
        dissolvingNumber = make("dotFragment", vertex: "dissolveVertex", blend: .add)
        let speck = make("speckFragment")
        self.speck = speck
        inks = [
            .fill: make("fillFragment"), .speck: speck, .dot: make("dotFragment"), .glow: make("glowFragment"),
            .brightDot: make("dotFragment", blend: .add), .brightGlow: make("glowFragment", blend: .add),
            .brightWave: make("waveFragment", blend: .add), .brightStar: make("starFragment", blend: .add)
        ]
    }

    func pipeline(for ink: Ink) -> MTLRenderPipelineState {
        switch ink {
        case .picture(.inhale), .picture(.exhale): lettering
        case .picture: picture
        case .brightPicture: brightPicture
        case .sweptPicture: sweptPicture
        case .softPicture: softPicture
        case .number: number
        case .phraseGrains: phraseGrains
        case .phraseLights: phraseLights
        case .arrivalGrains: arrival
        case .ring: ring
        case .tethers: tethers
        case .tetherLights: tetherLights
        case .dissolvingNumber: dissolvingNumber
        case .fill, .speck, .dot, .glow, .brightDot, .brightGlow, .brightWave, .brightStar: inks[ink] ?? speck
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

    /// A quad, or a longer ribbon when given more vertices.
    func drawQuad(_ pipeline: MTLRenderPipelineState, vertices: Int = 4, instances: Int = 1) {
        setRenderPipelineState(pipeline)
        drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: vertices, instanceCount: instances)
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

    /// The bold SLEEP silhouette. The prototype draws it at three quarters of the screen's
    /// point size, and that low resolution is what softens the letter edges.
    static func title(for screen: CGSize) -> Lettering {
        let art = canvas(width: Int(screen.width * 0.75), height: max(256, Int(screen.height * 0.75)))
        var fontSize = min(art.size.width * 0.216, art.size.height * 0.38, 220)
        let natural = advance("SLEEP", .systemFont(ofSize: fontSize, weight: .bold)) + fontSize * 0.36
        fontSize *= min(1, art.size.width * 0.9 / natural)
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let tracking = fontSize * 0.09
        var x = (art.size.width - advance("SLEEP", font) - tracking * 4) / 2
        for letter in "SLEEP".map({ String($0) }) {
            art.draw(letter, font: font, x: x, middle: art.size.height * 0.52)
            x += advance(letter, font) + tracking
        }
        return art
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
        guard let data = art.context.data else { return [] }
        return (0..<PhraseCloud.height).flatMap { row in
            UnsafeRawBufferPointer(start: data + row * art.context.bytesPerRow, count: PhraseCloud.width)
        }
    }

    func makeTexture(device: MTLDevice?) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: context.width, height: context.height, mipmapped: false)
        guard let data = context.data, let texture = device?.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, context.width, context.height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }
}
