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

/// Where the knot of a thought was when it left, without its text.
struct Departure: Identifiable, Equatable {
    let id: UUID
    let star: CGPoint
    let leftAt: TimeInterval
    /// Counts the released thoughts of the night, so that no two fall alike.
    var serial = 0
}

/// Eight places around the figure, and the figure's own place in the sky.
struct ThoughtLayout {
    /// Distances from the figure's heart, in its own units.
    let slots: [(x: Double, y: Double)] = [(-24, -19), (24, -5), (-17, 24), (17, 24), (-25, 3), (20, -26), (0, -31), (0, 0)]
    private(set) var size = CGSize(width: 390, height: 844)

    /// The sky ends above the controls, which move with the keyboard. Everything follows gently.
    private var room = (from: 700.0, to: 700.0, since: -TimeInterval.infinity)
    private static let settling: TimeInterval = 0.45
    /// Half the height of a thought with one line of words. Its knot sits this far above its middle.
    static let knotOffset = 15.0

    /// Where the figure rests, and how large one of its units is.
    struct Figure: Equatable {
        var heart: Double
        var scale: Double
    }

    mutating func fit(size: CGSize, floor bottom: Double, at time: TimeInterval) {
        // The first measurement applies at once.
        let isFirst = room.since == -.infinity || size != self.size
        self.size = size
        let bottom = max(128, bottom)
        guard bottom != room.to else { return }
        room = (isFirst ? bottom : room.from + (room.to - room.from) * settled(at: time), bottom, time)
    }

    private func settled(at time: TimeInterval) -> Double { ease((time - room.since) / Self.settling) }

    /// The place the sky is painted for, with the keyboard away.
    static func restingFigure(in size: CGSize) -> Figure {
        Figure(heart: Double(size.height) * 0.46, scale: max(1, min(Double(size.width) / 83, 11)))
    }

    private func figure(room: Double) -> Figure {
        let rest = Self.restingFigure(in: size)
        return Figure(heart: min(rest.heart, room * 0.54 + 10), scale: max(1, min(rest.scale, room / 80)))
    }

    func figure(at time: TimeInterval) -> Figure {
        let from = figure(room: room.from), to = figure(room: room.to), blend = settled(at: time)
        return Figure(heart: from.heart + (to.heart - from.heart) * blend, scale: from.scale + (to.scale - from.scale) * blend)
    }

    /// The middle of a thought, before it drifts.
    private func home(_ slot: Int, room: Double) -> (x: Double, y: Double) {
        let width = Double(size.width), figure = figure(room: room)
        let margin = min(82, width * 0.15)
        var x = width / 2 + slots[slot].x * min(width / 83, max(figure.scale, width / 110), 13)
        var y = figure.heart + slots[slot].y * figure.scale
        if room < 355 {
            // Little is left above the keyboard, so the thoughts stand in rows.
            let place = [0, 2, 6, 8, 3, 5, 1, 7][slot]
            x = width * (Double(place % 3) + 0.5) / 3
            y = room * (Double(place / 3) + 0.5) / 3 + 8
        }
        return (min(width - margin, max(margin, x)), min(room - 26, max(64, y)))
    }

    /// The knot of a thought, wandering a little. Its words hang below it.
    func star(of thought: Thought, at time: TimeInterval, reduceMotion: Bool) -> CGPoint {
        let from = home(thought.slot, room: room.from), to = home(thought.slot, room: room.to), blend = settled(at: time)
        let phase = Double(thought.slot) * 1.77, drift = reduceMotion ? 0 : 4.0
        return CGPoint(x: from.x + (to.x - from.x) * blend + sin(time * 0.48 + phase) * drift,
                       y: from.y + (to.y - from.y) * blend + sin(time * 0.57 + phase * 1.3) * drift - Self.knotOffset)
    }

    /// Where the nth saved light comes to rest, high in the sky.
    static func savedLight(_ index: Int, in size: CGSize) -> CGPoint {
        let x = 0.16 + 0.68 * (Double(index) * 1.77 * 0.618).truncatingRemainder(dividingBy: 1)
        return CGPoint(x: Double(size.width) * x, y: Double(size.height) * 0.075)
    }
}
