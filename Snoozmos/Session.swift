import Foundation
import Observation

/// Monotonic elapsed time that can stand still while the app is in the background.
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
    enum Stage: Equatable {
        case entrance, entering, thoughts, lastTrail, journey, dark, rescue, waking

        /// The sequences that carry on by themselves. The screen must not lock while they play.
        var isPassive: Bool { self == .lastTrail || self == .journey || self == .rescue }
    }

    enum Submission: Equatable { case accepted, empty, full, unavailable }

    nonisolated static let holdThreshold: TimeInterval = 0.65
    nonisolated static let saveThreshold: TimeInterval = 0.68
    nonisolated static let trailDuration: TimeInterval = 2.5
    nonisolated static let farewellDuration: TimeInterval = 0.66

    private(set) var stage = Stage.entrance
    private(set) var thoughts: [Thought] = []
    /// Thoughts that just left, kept a moment longer so their words can fade.
    private(set) var farewells: [(thought: Thought, leftAt: TimeInterval)] = []
    private(set) var savedLights: [Departure] = []
    private(set) var pressedThought: Thought.ID?
    /// Where tonight ends. Chosen once, when the title is left.
    private(set) var world: World?
    private(set) var farewell = Farewell()
    /// True after a long silence: nothing moves and the phone may lock until the viewer returns.
    private(set) var isResting = false
    @ObservationIgnored private(set) var trails: [Departure] = []

    let saved: SavedThoughts
    @ObservationIgnored var reduceMotion = false

    @ObservationIgnored private let chooseWorld: () -> World
    @ObservationIgnored private var timeline: Timeline
    @ObservationIgnored private var titlePressedAt: TimeInterval?
    @ObservationIgnored private var thoughtPressedAt: TimeInterval = 0
    @ObservationIgnored private var firstThoughtsShown = 0
    @ObservationIgnored private var enteredAt: TimeInterval?
    @ObservationIgnored private var journeyStartsAt: TimeInterval?
    @ObservationIgnored private var rescuedAt: TimeInterval?
    @ObservationIgnored private var wokeAt: TimeInterval?
    /// How dark the hold had already made the sky when the rescue began.
    @ObservationIgnored private(set) var rescueShade = 0.0

    init(clock: @escaping Timeline.Clock, saved: SavedThoughts, chooseWorld: @escaping () -> World = { World.next() }) {
        self.chooseWorld = chooseWorld
        timeline = Timeline(clock: clock)
        self.saved = saved
    }

    // MARK: Time

    var elapsed: TimeInterval { timeline.elapsed }
    /// Seconds since the tap that left the entrance.
    var passage: TimeInterval? { enteredAt.map { elapsed - $0 } }
    /// Seconds since the countdown began. Negative while the last trail falls.
    var journeyTime: TimeInterval? { journeyStartsAt.map { elapsed - $0 } }
    var rescueTime: TimeInterval? { rescuedAt.map { elapsed - $0 } }
    /// How much of the world is left as the viewer lets go of it.
    var visibility: Farewell.Visibility { farewell.visibility(at: elapsed) }

    /// When the world is complete and the shared breathing begins.
    private var worldReadyAt: TimeInterval? {
        rescuedAt.map { $0 + Rescue.ready } ?? journeyStartsAt.map { $0 + Journey.ready }
    }

    /// 0 at the title, 1 once the viewer has arrived in the star field.
    var depth: Double { passage.map { Passage.depth(at: $0, reduceMotion: reduceMotion) } ?? 0 }

    /// 0 at black, 1 when the title has fully returned. Nil unless waking.
    var wakeProgress: Double? {
        wokeAt.map { ease((elapsed - $0) / Waking.duration(reduceMotion: reduceMotion)) }
    }

    /// Visibility of SLEEP and its light.
    var titleFade: Double {
        if let passage { return Passage.titleFade(at: passage, reduceMotion: reduceMotion) }
        return wakeProgress.map { ease(($0 - 0.08) / 0.92) } ?? 1
    }

    /// Moves the night forward. Safe to call at any rate, and after any gap.
    func advance() {
        let now = elapsed
        if stage == .entering || stage == .thoughts { advanceThoughts(now) }
        if stage == .lastTrail, let journeyTime, journeyTime >= 0 { stage = .journey }
        if stage == .journey || stage == .rescue { advanceFarewell(now) }
        if stage == .waking, let wokeAt, now - wokeAt >= Waking.duration(reduceMotion: reduceMotion) {
            self.wokeAt = nil
            stage = .entrance
        }
        if !farewells.isEmpty { farewells.removeAll { now - $0.leftAt > Self.farewellDuration } }
        trails.removeAll { now - $0.leftAt > Self.trailDuration * 1.3 }
    }

    private func advanceFarewell(_ now: TimeInterval) {
        guard let worldReadyAt else { return }
        if farewell.stage == .resting, now >= worldReadyAt + Farewell.begins {
            farewell = Farewell(stage: .awaitingFirst, since: worldReadyAt + Farewell.begins)
        }
        if farewell.stage == .releasing, now >= farewell.since + Farewell.releaseEnds {
            farewell = Farewell(stage: .awaitingLast, since: farewell.since + Farewell.releaseEnds)
        }
        if farewell.stage == .fading, now >= farewell.since + Farewell.fadeEnds { stage = .dark }
        if farewell.isWaiting, !isResting, now - farewell.since >= Farewell.patience {
            isResting = true
            timeline.pause()
        }
    }

    /// A gentle breath out, heard or tapped. The first lets the ring and the sleeper go, the second the lamp.
    func exhale() {
        guard stage == .journey || stage == .rescue, farewell.isWaiting else { return }
        stayAwake()
        farewell = Farewell(stage: farewell.stage == .awaitingFirst ? .releasing : .fading, since: elapsed)
    }

    /// Gives the viewer another minute, for example to answer the microphone question.
    func stayAwake() {
        guard farewell.isWaiting else { return }
        if isResting {
            isResting = false
            timeline.resume()
        }
        farewell.since = elapsed
    }

    private func advanceThoughts(_ now: TimeInterval) {
        guard let enteredAt else { return }
        while firstThoughtsShown < Thought.first.count {
            let due = enteredAt + Passage.thoughtAppears(firstThoughtsShown, reduceMotion: reduceMotion)
            guard now >= due else { break }
            thoughts.append(Thought(id: UUID(), label: Thought.first[firstThoughtsShown],
                                    slot: firstThoughtsShown, appearedAt: due, isCustom: false))
            firstThoughtsShown += 1
        }
        if stage == .entering, now - enteredAt >= Passage.controlsAppear(reduceMotion: reduceMotion) {
            stage = .thoughts
        }
        if let id = pressedThought, now - thoughtPressedAt >= Self.saveThreshold { keep(id) }
    }

    /// Before the descent the night waits for the viewer. Once it is under way it carries on,
    /// so locking the phone never freezes the countdown or replays it hours later.
    func suspend() {
        cancelPresses()
        if !stage.isPassive { timeline.pause() }
    }

    func resume() {
        if isResting { stayAwake() } else { timeline.resume() }
    }

    /// Stands still at any stage, while a system question covers the screen.
    func pause() {
        cancelPresses()
        timeline.pause()
    }

    func cancelPresses() {
        titlePressedAt = nil
        pressedThought = nil
    }

    // MARK: Title

    // Press times are touch timestamps (seconds since boot), so a dropped frame
    // cannot turn a tap into a hold.

    func pressBegan(at time: TimeInterval) {
        guard stage == .entrance, titlePressedAt == nil else { return }
        titlePressedAt = time
    }

    func pressEnded(at time: TimeInterval) {
        guard let start = titlePressedAt else { return }
        titlePressedAt = nil
        if time - start < Self.holdThreshold {
            enter()
        } else {
            beginRescue(shade: 0.68 * ease((time - start) / 0.95))
        }
    }

    func pressCancelled() { titlePressedAt = nil }

    /// How strongly a press in progress is quieting the sky, from 0 to 1.
    func pressure(at time: TimeInterval) -> Double {
        titlePressedAt.map { ease((time - $0) / 0.95) } ?? 0
    }

    func enter() {
        guard stage == .entrance else { return }
        cancelPresses()
        world = chooseWorld()
        enteredAt = elapsed
        stage = .entering
    }

    func beginRescue(shade: Double = 0) {
        guard stage == .entrance else { return }
        cancelPresses()
        world = chooseWorld()
        rescueShade = shade
        rescuedAt = elapsed
        stage = .rescue
    }

    // MARK: Thoughts

    private var acceptsThoughts: Bool { stage == .entering || stage == .thoughts }

    func submit(_ text: String) -> Submission {
        guard stage == .thoughts else { return .unavailable }
        let label = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Thought.limit))
        guard !label.isEmpty else { return .empty }
        let taken = Set(thoughts.map(\.slot))
        guard let slot = ThoughtLayout.slots.indices.first(where: { !taken.contains($0) }) else { return .full }
        thoughts.append(Thought(id: UUID(), label: label, slot: slot, appearedAt: elapsed, isCustom: true))
        return .accepted
    }

    func thoughtPressBegan(_ id: Thought.ID) {
        guard acceptsThoughts, pressedThought == nil, thoughts.contains(where: { $0.id == id }) else { return }
        pressedThought = id
        thoughtPressedAt = elapsed
    }

    /// Lifting the finger releases the thought, unless the hold already saved it.
    func thoughtPressEnded(_ id: Thought.ID) {
        guard pressedThought == id else { return }
        if elapsed - thoughtPressedAt >= Self.saveThreshold { keep(id) } else { release(id) }
    }

    func thoughtPressCancelled(_ id: Thought.ID) {
        if pressedThought == id { pressedThought = nil }
    }

    func release(_ id: Thought.ID) {
        guard let thought = depart(id) else { return }
        trails.append(Departure(thought, at: elapsed))
        beginLastTrailIfEmpty()
    }

    func keep(_ id: Thought.ID) {
        guard let thought = depart(id) else { return }
        saved.add(thought.label)
        savedLights.append(Departure(thought, at: elapsed))
        beginLastTrailIfEmpty()
    }

    private func depart(_ id: Thought.ID) -> Thought? {
        guard acceptsThoughts, let index = thoughts.firstIndex(where: { $0.id == id }) else { return nil }
        if pressedThought == id { pressedThought = nil }
        let thought = thoughts.remove(at: index)
        farewells.append((thought, elapsed))
        return thought
    }

    private func beginLastTrailIfEmpty() {
        guard thoughts.isEmpty, firstThoughtsShown == Thought.first.count else { return }
        journeyStartsAt = elapsed + Journey.lastTrail
        stage = .lastTrail
    }

    // MARK: Return

    func wake() {
        guard stage == .dark else { return }
        clear()
        wokeAt = elapsed
        stage = .waking
    }

    /// Leaves the night at once, from wherever it is, for the morning page.
    func returnToEntrance() {
        clear()
        wokeAt = nil
        stage = .entrance
    }

    private func clear() {
        cancelPresses()
        if isResting {
            isResting = false
            timeline.resume()
        }
        farewell = Farewell()
        world = nil
        thoughts = []
        farewells = []
        savedLights = []
        trails = []
        firstThoughtsShown = 0
        enteredAt = nil
        journeyStartsAt = nil
        rescuedAt = nil
    }

    #if DEBUG
    /// Starts inside the descent, for checking one moment without sitting through the rest.
    func jump(toJourney time: TimeInterval) {
        world = LaunchOptions.world ?? chooseWorld()
        firstThoughtsShown = Thought.first.count
        enteredAt = elapsed - 10
        journeyStartsAt = elapsed - time
        stage = .journey
    }
    #endif
}
