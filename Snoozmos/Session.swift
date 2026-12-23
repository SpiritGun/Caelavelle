import Foundation
import Observation
import QuartzCore

/// Smoothstep with clamped input. Every eased value in the journey uses this curve.
func ease(_ x: Double) -> Double {
    let x = min(1, max(0, x))
    return x * x * (3 - 2 * x)
}

/// Monotonic elapsed time that stands still while the app is in the background.
struct Timeline {
    typealias Clock = () -> TimeInterval

    private let clock: Clock
    private var startedAt: TimeInterval
    private var pausedAt: TimeInterval?

    init(clock: @escaping Clock) {
        self.clock = clock
        startedAt = clock()
    }

    var elapsed: TimeInterval { (pausedAt ?? clock()) - startedAt }

    mutating func pause() {
        if pausedAt == nil { pausedAt = clock() }
    }

    mutating func resume() {
        guard let pausedAt else { return }
        startedAt += clock() - pausedAt
        self.pausedAt = nil
    }
}

/// The single source of truth for where the viewer is in the night.
@MainActor
@Observable
final class Session {
    enum Stage: Equatable { case entrance, entering, rescue }
    enum Outcome: Equatable { case enter, rescue, cancelled }

    static let holdThreshold: TimeInterval = 0.65
    /// Phase 1 only. Later phases replace this with the passage and the rescue path.
    static let temporaryReturnDelay: TimeInterval = 1.6

    private(set) var stage = Stage.entrance
    private(set) var lastOutcome: Outcome?
    private(set) var outcomeCount = 0

    @ObservationIgnored private var timeline: Timeline
    @ObservationIgnored private var stageStartedAt: TimeInterval = 0
    @ObservationIgnored private var pressStartedAt: TimeInterval?

    init(clock: @escaping Timeline.Clock = CACurrentMediaTime) {
        timeline = Timeline(clock: clock)
    }

    var elapsed: TimeInterval { timeline.elapsed }

    // Press times are touch timestamps (seconds since boot), so a dropped frame
    // cannot turn a tap into a hold.

    func pressBegan(at time: TimeInterval) {
        guard stage == .entrance, pressStartedAt == nil else { return }
        pressStartedAt = time
    }

    func pressEnded(at time: TimeInterval) {
        guard let start = pressStartedAt else { return }
        pressStartedAt = nil
        time - start < Self.holdThreshold ? enter() : beginRescue()
    }

    func pressCancelled() {
        guard pressStartedAt != nil else { return }
        pressStartedAt = nil
        record(.cancelled)
    }

    /// How strongly a press in progress is quieting the sky, from 0 to 1.
    func pressure(at time: TimeInterval) -> Double {
        pressStartedAt.map { ease((time - $0) / 0.95) } ?? 0
    }

    func enter() { leaveEntrance(for: .entering, outcome: .enter) }
    func beginRescue() { leaveEntrance(for: .rescue, outcome: .rescue) }

    func advance() {
        if stage != .entrance, elapsed - stageStartedAt >= Self.temporaryReturnDelay {
            stage = .entrance
        }
    }

    func suspend() {
        pressCancelled()
        timeline.pause()
    }

    func resume() { timeline.resume() }

    private func leaveEntrance(for next: Stage, outcome: Outcome) {
        guard stage == .entrance else { return }
        pressStartedAt = nil
        stage = next
        stageStartedAt = elapsed
        record(outcome)
    }

    private func record(_ outcome: Outcome) {
        lastOutcome = outcome
        outcomeCount += 1
    }
}
