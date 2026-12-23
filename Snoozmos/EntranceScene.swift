import SpriteKit
import UIKit

/// The living sky behind the entrance. Drawing only: all decisions belong to `Session`.
final class EntranceScene: SKScene {
    private struct Star {
        var x, y, z, speed, size, peak: Double
        let node: SKSpriteNode
    }

    private let session: Session
    var reduceMotion = false

    private let space = SKSpriteNode(color: .black, size: .zero)
    private let title = SKSpriteNode()
    private let veil = SKSpriteNode(color: .black, size: .zero)
    private let starField = SKNode()
    private var stars: [Star] = []

    private let spaceSize = SKUniform(name: "u_size", vectorFloat2: .zero)
    private let titleSize = SKUniform(name: "u_size", vectorFloat2: .zero)
    private let clock = SKUniform(name: "u_clock", float: 0)
    private let breath = SKUniform(name: "u_breath", float: 0)
    private let fade = SKUniform(name: "u_fade", float: 0)
    private let lean = SKUniform(name: "u_lean", vectorFloat2: .zero)
    private let stretch = SKUniform(name: "u_stretch", float: 0.28)

    private var lastElapsed: TimeInterval?
    private var quiet = 0.0
    private var activeTouch: UITouch?

    init(session: Session) {
        self.session = session
        super.init(size: .zero)
        scaleMode = .resizeFill
        backgroundColor = .black

        space.shader = SKShader(source: EntranceShaders.space,
                                uniforms: [spaceSize, clock, breath, fade])
        space.blendMode = .replace
        space.zPosition = 0
        starField.zPosition = 1
        title.shader = SKShader(source: EntranceShaders.title,
                                uniforms: [titleSize, lean, stretch, fade])
        title.blendMode = .add
        title.zPosition = 2
        veil.alpha = 0
        veil.zPosition = 3
        for node in [space, starField, title, veil] { addChild(node) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Layout

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = false
        layOut()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        // SKScene can call this from its initializer, before the nodes are attached.
        if size != oldSize, space.parent != nil { layOut() }
    }

    private func layOut() {
        guard size.width > 1, size.height > 1 else { return }
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        for node in [space, veil] {
            node.position = middle
            node.size = size
        }
        spaceSize.vectorFloat2Value = [Float(size.width), Float(size.height)]

        let mask = Self.titleMask(width: size.width, scale: view?.window?.screen.scale ?? 3)
        title.texture = SKTexture(image: mask)
        title.size = mask.size
        title.position = CGPoint(x: middle.x, y: size.height * 0.54)
        titleSize.vectorFloat2Value = [Float(mask.size.width), Float(mask.size.height)]
        makeStars()
    }

    /// SLEEP in New York, widely tracked, with clear room above and below for the rays.
    private static func titleMask(width: CGFloat, scale: CGFloat) -> UIImage {
        func line(_ pointSize: CGFloat) -> NSAttributedString {
            let base = UIFont.systemFont(ofSize: pointSize, weight: .medium)
            let font = base.fontDescriptor.withDesign(.serif)
                .map { UIFont(descriptor: $0, size: pointSize) } ?? base
            let text = NSMutableAttributedString(string: "SLEEP", attributes: [
                .font: font, .foregroundColor: UIColor.white, .kern: pointSize * 0.36
            ])
            // No tracking after the last letter, so the word is optically centered.
            text.removeAttribute(.kern, range: NSRange(location: 4, length: 1))
            return text
        }
        let pointSize = 100 * min(width * 0.8, 520) / line(100).size().width
        let text = line(pointSize)
        let bounds = text.size()
        let font = text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        let capMiddle = (font?.ascender ?? bounds.height * 0.8) - (font?.capHeight ?? pointSize * 0.7) / 2

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let canvas = CGSize(width: width, height: (pointSize * 2.6).rounded(.up))
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            text.draw(at: CGPoint(x: (canvas.width - bounds.width) / 2,
                                  y: canvas.height / 2 - capMiddle))
        }
    }

    // MARK: Stars

    private static let starColors: [UIColor] = [
        UIColor(red: 0.91, green: 0.84, blue: 0.77, alpha: 1),
        UIColor(red: 0.79, green: 0.72, blue: 0.64, alpha: 1),
        UIColor(red: 0.66, green: 0.60, blue: 0.50, alpha: 1),
        UIColor(red: 0.96, green: 0.65, blue: 0.14, alpha: 1)
    ]

    private static let dot: SKTexture = {
        let side: CGFloat = 32
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let colors = [UIColor.white.cgColor, UIColor.white.cgColor,
                          UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colors, locations: [0, 0.6, 1]) else { return }
            let center = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                                 endCenter: center, endRadius: side / 2, options: [])
        }
        return SKTexture(image: image)
    }()

    private func makeStars() {
        starField.removeAllChildren()
        let count = min(85, Int(size.width * size.height / 14_000))
        stars = (0..<count).map { _ in
            let node = SKSpriteNode(texture: Self.dot)
            node.colorBlendFactor = 1
            node.alpha = 0
            starField.addChild(node)
            var star = Star(x: 0, y: 0, z: 0, speed: 0, size: 0, peak: 0, node: node)
            renew(&star, depth: .random(in: 0.05...1))
            return star
        }
    }

    private func renew(_ star: inout Star, depth: Double) {
        star.x = .random(in: -1.2...1.2)
        star.y = .random(in: -0.95...0.95)
        star.z = depth
        star.speed = .random(in: 0.045...0.096) // depth per second
        star.size = .random(in: 0.8...2.0)
        star.peak = .random(in: 0.16...0.38)
        star.node.color = Self.starColors[Double.random(in: 0...1) < 0.14 ? 3 : .random(in: 0...2)]
    }

    private func moveStars(by delta: TimeInterval, breath: Double, brightness: Double) {
        let width = size.width, height = size.height
        let reach = max(width, height) * 0.62 * 0.36
        let horizon = height * 0.42 + min(width, height) * (0.14 + 0.055 * breath) * 0.18
        for index in stars.indices {
            stars[index].z -= stars[index].speed * delta
            var star = stars[index]
            let x = width / 2 + star.x * reach / star.z
            let y = horizon + star.y * reach / star.z
            if star.z <= 0.04 || x < -40 || x > width + 40 || y < -40 || y > height + 40 {
                renew(&star, depth: 1)
                star.node.alpha = 0
                stars[index] = star
                continue
            }
            let near = star.z > 0.55 ? (1 - star.z) / 0.45 : min(1, (star.z - 0.04) / 0.18)
            let edge = max(abs(x - width / 2) / (width * 0.52), abs(y - height / 2) / (height * 0.52))
            let border = min(1, max(0, 1 - (edge - 0.8) / 0.25))
            let radius = min(2.6, star.size * (0.45 + (1 - star.z) * 1.45))
            star.node.position = CGPoint(x: x, y: y)
            star.node.size = CGSize(width: radius * 2.5, height: radius * 2.5)
            star.node.alpha = star.peak * near * border * brightness
        }
    }

    // MARK: Frame

    override func update(_ currentTime: TimeInterval) {
        session.advance()
        let t = session.elapsed
        // A long gap means a stall, not travel. Never let the sky lurch.
        let delta = min(0.1, max(0, t - (lastElapsed ?? t)))
        lastElapsed = t

        let target = session.stage == .rescue ? 1 : session.pressure(at: CACurrentMediaTime())
        // Follow a growing press exactly, then let the light return softly.
        quiet = target >= quiet ? target : max(target, quiet * exp(-delta / 0.45))
        if quiet < 0.001 { quiet = 0 }

        let swell = 0.5 - 0.5 * cos(t / 10 * 2 * .pi)
        let intro = ease(t / 2.2)
        let drift = reduceMotion ? 0.35 : 1

        clock.floatValue = Float(t * drift)
        breath.floatValue = Float(swell)
        fade.floatValue = Float(intro)
        stretch.floatValue = Float(0.28 + 0.05 * swell)

        // The light orbits behind the word and the beams lean away from it.
        let lightX = sin(t * 0.45 * drift) * size.width * 0.14
        let lightY = -0.02 * size.height + cos(t * 0.35 * drift) * size.height * 0.07
        lean.vectorFloat2Value = [Float(-lightX * 0.24), Float(lightY * 0.24)]

        veil.alpha = 0.68 * quiet
        moveStars(by: delta * drift * (1 - 0.96 * quiet), breath: swell, brightness: intro)
    }

    // MARK: Touch

    /// The same generous area around the word as the prototype.
    private var titleZone: CGRect {
        let zone = CGSize(width: size.width * 0.96, height: min(min(size.width, size.height) * 0.58, 420))
        return CGRect(x: (size.width - zone.width) / 2, y: (size.height - zone.height) / 2,
                      width: zone.width, height: zone.height)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = touches.first,
              titleZone.contains(touch.location(in: self)) else { return }
        activeTouch = touch
        session.pressBegan(at: touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        if !titleZone.insetBy(dx: -24, dy: -24).contains(touch.location(in: self)) {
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
