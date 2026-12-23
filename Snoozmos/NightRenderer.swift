import MetalKit
import SwiftUI
import UIKit

/// Hosts the Metal entrance. Drawing and touches only: all decisions belong to `Session`.
struct EntranceCanvas: UIViewRepresentable {
    let session: Session
    let isPaused: Bool

    func makeUIView(context: Context) -> EntranceMetalView { EntranceMetalView(session: session) }

    func updateUIView(_ view: EntranceMetalView, context: Context) { view.isPaused = isPaused }
}

/// Matches `EntranceUniforms` in EntranceShaders.metal.
private struct EntranceUniforms {
    var resolution = SIMD2<Float>.zero
    var light = SIMD2<Float>.zero
    var viewport = SIMD2<Float>.zero
    var time: Float = 0
    var fade: Float = 1
    var hold: Float = 0
}

final class EntranceMetalView: MTKView, MTKViewDelegate {
    private let session: Session
    private let queue: MTLCommandQueue
    private let lightPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    // Not "mask": UIView already has a property with that name.
    private var titleTexture: MTLTexture?
    private var lightTexture: MTLTexture?
    private var preparedSize = CGSize.zero

    private var lastElapsed: TimeInterval?
    private var veil = 0.0
    private var camera = CGPoint.zero
    private var cameraTarget = CGPoint.zero
    private var activeTouch: UITouch?

    init(session: Session) {
        // Every device that runs iOS 17 has Metal, and the shaders ship compiled in the
        // app, so a failure here is a broken build rather than something to recover from.
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { fatalError("Metal is unavailable") }
        self.session = session
        self.queue = queue

        func pipeline(_ fragment: String) -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "entranceVertex")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            do { return try device.makeRenderPipelineState(descriptor: descriptor) } catch {
                fatalError("Entrance pipeline \(fragment): \(error)")
            }
        }
        lightPipeline = pipeline("entranceLight")
        compositePipeline = pipeline("entranceComposite")
        super.init(frame: .zero, device: device)

        // Values are already sRGB-encoded: store them untouched and tag the layer as sRGB,
        // which is how a browser presents a WebGL canvas.
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isOpaque = true
        preferredFramesPerSecond = 60
        isMultipleTouchEnabled = false
        delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Resources

    private func prepare(for size: CGSize) {
        guard size != preparedSize, let device else { return }
        preparedSize = size
        titleTexture = Self.makeTitleTexture(for: size, device: device)

        let scale = min(contentScaleFactor, 1.5)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: max(1, Int(size.width * scale)),
            height: max(1, Int(size.height * scale)), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        lightTexture = device.makeTexture(descriptor: descriptor)
    }

    /// The bold SLEEP silhouette. The prototype draws it at three quarters of the screen's
    /// point size, and that low resolution is what softens the letter edges.
    private static func makeTitleTexture(for size: CGSize, device: MTLDevice) -> MTLTexture? {
        let width = max(1, Int(size.width * 0.75)), height = max(256, Int(size.height * 0.75))
        let fontSize = min(CGFloat(width) * 0.216, CGFloat(height) * 0.38, 220)
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        func advance(_ text: String) -> CGFloat {
            NSAttributedString(string: text, attributes: [.font: font]).size().width
        }

        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        let tracking = fontSize * 0.09
        var x = (CGFloat(width) - advance("SLEEP") - tracking * 4) / 2
        // Canvas textBaseline "middle" puts the middle of the font's box on the given line.
        let baseline = CGFloat(height) * 0.52 + (font.ascender + font.descender) / 2
        for letter in "SLEEP".map(String.init) {
            NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: UIColor.white])
                .draw(at: CGPoint(x: x, y: baseline - font.ascender))
            x += advance(letter) + tracking
        }
        UIGraphicsPopContext()

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        guard let data = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }

    // MARK: Frame

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        session.advance()
        let size = bounds.size
        guard size.width > 1, size.height > 1 else { return }
        prepare(for: size)
        var uniforms = makeUniforms(for: size)

        guard let titleTexture, let lightTexture, let commands = queue.makeCommandBuffer(),
              let screen = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        let offscreen = MTLRenderPassDescriptor()
        offscreen.colorAttachments[0].texture = lightTexture
        offscreen.colorAttachments[0].loadAction = .dontCare
        offscreen.colorAttachments[0].storeAction = .store

        for (pass, pipeline, source) in [(offscreen, lightPipeline, titleTexture),
                                           (screen, compositePipeline, lightTexture)] {
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<EntranceUniforms>.stride, index: 0)
            encoder.setFragmentTexture(source, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()
        }
        commands.present(drawable)
        commands.commit()
    }

    private func makeUniforms(for size: CGSize) -> EntranceUniforms {
        let t = EntranceClock.frozenTime ?? session.elapsed
        let delta = min(0.1, max(0, t - (lastElapsed ?? t)))
        lastElapsed = t

        let target = session.stage == .rescue ? 1 : session.pressure(at: CACurrentMediaTime())
        // Follow a growing press exactly, then let the light return softly.
        veil = target >= veil ? target : max(target, veil * exp(-delta / 0.45))

        // The prototype eases the camera by 3.5% per frame at 60 fps.
        let follow = CGFloat(1 - pow(1 - 0.035, delta * 60))
        camera.x += (cameraTarget.x - camera.x) * follow
        camera.y += (cameraTarget.y - camera.y) * follow

        var uniforms = EntranceUniforms()
        uniforms.resolution = [Float(lightTexture?.width ?? 1), Float(lightTexture?.height ?? 1)]
        uniforms.viewport = [Float(size.width), Float(size.height)]
        let leanX = Double(camera.x / size.width) * 0.85
        let leanY = Double(camera.y / size.height) * 0.65
        let lightX = 0.5 + sin(t * 0.38) * 0.14 - leanX
        let lightY = 0.52 + cos(t * 0.28) * 0.07 + leanY
        uniforms.light = [Float(lightX), Float(lightY)]
        uniforms.time = Float(t.truncatingRemainder(dividingBy: 1))
        uniforms.hold = Float(0.68 * veil)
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
        guard activeTouch == nil, let touch = touches.first,
              titleZone.contains(touch.location(in: self)) else { return }
        activeTouch = touch
        session.pressBegan(at: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: self)
        // The light leans away from a moving finger, as it does from the pointer.
        cameraTarget = CGPoint(x: (point.x / bounds.width - 0.5) * 44, y: (point.y / bounds.height - 0.5) * 28)
        if touch === activeTouch, !titleZone.insetBy(dx: -24, dy: -24).contains(point) {
            activeTouch = nil
            session.pressCancelled()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        session.pressEnded(at: touch.timestamp)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        session.pressCancelled()
    }
}

/// Lets parity captures hold the entrance at an exact time: launch with `-entranceTime 5`.
enum EntranceClock {
    #if DEBUG || QA
    static let frozenTime = UserDefaults.standard.string(forKey: "entranceTime").flatMap(Double.init)
    #else
    static let frozenTime: Double? = nil
    #endif
}
