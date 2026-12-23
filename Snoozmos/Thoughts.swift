import Foundation

/// A thought floating in the night. Its text lives only here and is gone once released.
struct Thought: Identifiable, Equatable {
    let id: UUID
    let label: String
    let slot: Int
    let appearedAt: TimeInterval
    let isCustom: Bool

    static let limit = 48
    static let first = ["Tomorrow", "Can I?", "Less time"]
}

/// Where a thought was when it left, without its text.
struct Departure: Identifiable, Equatable {
    let id: UUID
    let slot: Int
    let appearedAt: TimeInterval
    let isCustom: Bool
    let leftAt: TimeInterval

    init(_ thought: Thought, at time: TimeInterval) {
        id = thought.id
        slot = thought.slot
        appearedAt = thought.appearedAt
        isCustom = thought.isCustom
        leftAt = time
    }
}

/// Positions in the star field, as pure functions of time.
enum ThoughtLayout {
    static let slots: [(x: Double, y: Double)] = [
        (0.26, 0.27), (0.73, 0.41), (0.31, 0.60), (0.64, 0.15),
        (0.70, 0.68), (0.24, 0.10), (0.26, 0.44), (0.74, 0.28)
    ]

    /// The star glyph sits this far above the middle of a thought.
    static let starLift = 10.0

    /// The middle of a thought, wandering in a slow loop.
    static func center(slot: Int, appearedAt: TimeInterval, isCustom: Bool, at time: TimeInterval,
                       in size: CGSize, reduceMotion: Bool) -> CGPoint {
        let home = slots[slot]
        var drift = (x: 0.0, y: 0.0)
        if !reduceMotion {
            let stops = [(x: 0.0, y: 0.0), (x: 0.01, y: -0.026), (x: 0.028, y: 0.003), (x: -0.02, y: 0.022), (x: 0.0, y: 0.0)]
            let duration = 13 + Double(slot % 5) * 1.5
            let age = max(0, time - appearedAt) + (isCustom ? Double(slot) * 3.4 : 0)
            let progress = (age / duration).truncatingRemainder(dividingBy: 1) * 4
            let leg = min(3, Int(progress))
            let blend = ease(progress - Double(leg))
            drift.x = stops[leg].x + (stops[leg + 1].x - stops[leg].x) * blend
            drift.y = stops[leg].y + (stops[leg + 1].y - stops[leg].y) * blend
        }
        return CGPoint(x: Double(size.width) * (home.x + drift.x), y: Double(size.height) * (home.y + drift.y))
    }

    /// The star of a thought at the moment it left.
    static func star(of departure: Departure, in size: CGSize, reduceMotion: Bool) -> CGPoint {
        let middle = center(slot: departure.slot, appearedAt: departure.appearedAt, isCustom: departure.isCustom,
                            at: departure.leftAt, in: size, reduceMotion: reduceMotion)
        return CGPoint(x: middle.x, y: middle.y - CGFloat(starLift))
    }

    /// Where the nth saved light comes to rest, high in the sky.
    static func savedLight(_ index: Int, in size: CGSize) -> CGPoint {
        let i = Double(index)
        let x = 0.14 + 0.72 * (0.47 + i * 0.618).truncatingRemainder(dividingBy: 1)
        let y = 0.05 + 0.13 * (0.3 + i * 0.37).truncatingRemainder(dividingBy: 1)
        return CGPoint(x: Double(size.width) * x, y: Double(size.height) * y)
    }
}
