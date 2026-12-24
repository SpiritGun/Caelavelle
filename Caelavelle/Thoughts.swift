import Foundation

/// A thought floating in the night. Its text lives only here and is gone once released.
struct Thought: Identifiable, Equatable {
    let id: UUID
    let label: String
    let slot: Int
    let appearedAt: TimeInterval
    let isCustom: Bool

    static let limit = 48
}

/// Where the star of a thought was when it left, without its text.
struct Departure: Identifiable, Equatable {
    let id: UUID
    let star: CGPoint
    let leftAt: TimeInterval
    /// Counts the released thoughts of the night, so that no two fall alike.
    var serial = 0
}

/// Tonight's places in the sky. Two columns of four, a little out of line and in a new order every night.
struct ThoughtLayout {
    /// Across the screen as a share of its width, and down it in rows from 0 to 4.
    private(set) var slots: [(x: Double, row: Double)]
    private(set) var size = CGSize(width: 390, height: 844)

    /// The sky ends above the controls, which move with the keyboard. The stars follow gently.
    private var floor = (from: 640.0, to: 640.0, since: -TimeInterval.infinity)
    private static let ceiling = 68.0
    private static let settling: TimeInterval = 0.45

    init(using random: inout some RandomNumberGenerator) {
        // The first three thoughts are always far apart: top, middle and bottom, on alternating sides.
        let left = Int.random(in: 0...1, using: &random)
        var order = [left, 3 - left + (Bool.random(using: &random) ? 2 : 0), 6 + left]
        order += (0..<8).filter { !order.contains($0) }.shuffled(using: &random)
        slots = order.map { place in
            (0.25 + 0.5 * Double(place % 2) + Double.random(in: -0.02...0.02, using: &random),
             Double(place / 2) + 0.5 + Double.random(in: -0.18...0.18, using: &random))
        }
    }

    init() {
        var random = SystemRandomNumberGenerator()
        self.init(using: &random)
    }

    mutating func fit(size: CGSize, floor bottom: Double, at time: TimeInterval) {
        // The first measurement applies at once.
        let isFirst = floor.since == -.infinity || size != self.size
        self.size = size
        guard bottom != floor.to else { return }
        floor = (isFirst ? bottom : self.bottom(at: time), bottom, time)
    }

    private func bottom(at time: TimeInterval) -> Double {
        floor.from + (floor.to - floor.from) * ease((time - floor.since) / Self.settling)
    }

    /// The star of a thought, wandering in a slow loop. Its words hang below it.
    func star(of thought: Thought, at time: TimeInterval, reduceMotion: Bool) -> CGPoint {
        let home = slots[thought.slot]
        var drift = (x: 0.0, y: 0.0)
        if !reduceMotion {
            let stops = [(at: 0.0, x: -0.01, y: 0.0), (at: 0.3, x: 0.0, y: -6.0), (at: 0.65, x: 0.01, y: 5.0), (at: 1.0, x: -0.01, y: 0.0)]
            let duration = 13 + Double(thought.slot % 5) * 1.5
            let age = max(0, time - thought.appearedAt) + (thought.isCustom ? Double(thought.slot) * 3.4 : 0)
            let progress = (age / duration).truncatingRemainder(dividingBy: 1)
            let leg = progress < 0.3 ? 0 : progress < 0.65 ? 1 : 2
            let from = stops[leg], to = stops[leg + 1]
            let blend = ease((progress - from.at) / (to.at - from.at))
            drift = (from.x + (to.x - from.x) * blend, from.y + (to.y - from.y) * blend)
        }
        let space = max(240, bottom(at: time) - Self.ceiling)
        return CGPoint(x: Double(size.width) * (home.x + drift.x),
                       y: Self.ceiling + home.row * space / 4 - 10 + drift.y)
    }

    /// Where the nth saved light comes to rest, high in the sky.
    static func savedLight(_ index: Int, in size: CGSize) -> CGPoint {
        let i = Double(index)
        let x = 0.14 + 0.72 * (0.47 + i * 0.618).truncatingRemainder(dividingBy: 1)
        let y = 0.05 + 0.13 * (0.3 + i * 0.37).truncatingRemainder(dividingBy: 1)
        return CGPoint(x: Double(size.width) * x, y: Double(size.height) * y)
    }
}
