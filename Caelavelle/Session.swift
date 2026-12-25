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
        /// `emptying` is the empty sky, from the last thought until its orb has become the 10.
        case entrance, entering, thoughts, emptying, journey, dark, rescue, waking

        var showsThoughts: Bool { self == .entering || self == .thoughts || self == .emptying }
        /// The sequences that carry on by themselves. The screen must not lock while they play.
        var isPassive: Bool { self == .emptying || self == .journey || self == .rescue }
    }

    enum Submission: Equatable { case accepted, empty, full, unavailable }

    /// Something that just happened to a thought, told once in the controls.
    enum Notice: Equatable { case released, saved, notSaved }

    nonisolated static let holdThreshold: TimeInterval = 0.65
    nonisolated static let saveThreshold: TimeInterval = 0.9
    nonisolated static let farewellDuration: TimeInterval = 1.15

    private(set) var stage = Stage.entrance
    private(set) var thoughts: [Thought] = []
    /// Thoughts that just left, kept a moment longer so their words can fade.
    private(set) var farewells: [(thought: Thought, star: CGPoint, leftAt: TimeInterval, isSaved: Bool)] = []
    private(set) var savedLights: [Departure] = []
    private(set) var pressedThought: Thought.ID?
    /// The latest notice, numbered so that the same one can be told twice.
    private(set) var notice: (kind: Notice, number: Int)?
    /// Where tonight ends. Chosen once, when the title is left.
    private(set) var world: World?
    private(set) var farewell = Farewell()
    @ObservationIgnored private(set) var trails: [Departure] = []
    @ObservationIgnored private(set) var layout = ThoughtLayout()
    /// The middle of the orb where the controls hold it.
    @ObservationIgnored var orbHome: CGPoint?

    let saved: SavedThoughts
    @ObservationIgnored var reduceMotion = false

    @ObservationIgnored private let chooseWorld: () -> World
    @ObservationIgnored private let dealThoughts: () -> [String]
    @ObservationIgnored private var dealt: [String] = []
    @ObservationIgnored private var timeline: Timeline
    @ObservationIgnored private var titlePressedAt: TimeInterval?
    @ObservationIgnored private var thoughtPressedAt: TimeInterval = 0
    @ObservationIgnored private var firstThoughtsShown = 0
    @ObservationIgnored private var enteredAt: TimeInterval?
    @ObservationIgnored private var releases = 0
    @ObservationIgnored private var emptiedAt: TimeInterval?
    @ObservationIgnored private var dissolvesAt: TimeInterval?
    @ObservationIgnored private var journeyStartsAt: TimeInterval?
    @ObservationIgnored private var rescuedAt: TimeInterval?
    @ObservationIgnored private var wokeAt: TimeInterval?
    /// How dark the hold had already made the sky when the rescue began.
    @ObservationIgnored private(set) var rescueShade = 0.0

    init(clock: @escaping Timeline.Clock, saved: SavedThoughts, chooseWorld: @escaping () -> World = { World.next() },
         dealThoughts: @escaping () -> [String] = { Nightly.tonight() }) {
        self.dealThoughts = dealThoughts
        self.chooseWorld = chooseWorld
        timeline = Timeline(clock: clock)
        self.saved = saved
    }

    // MARK: Time

    var elapsed: TimeInterval { timeline.elapsed }
    /// Seconds since the tap that left the entrance.
    var passage: TimeInterval? { enteredAt.map { elapsed - $0 } }
    /// Seconds since the countdown began. Nil until the stars of the 10 have gathered.
    var journeyTime: TimeInterval? { stage == .emptying ? nil : journeyStartsAt.map { elapsed - $0 } }
    /// How far the empty sky has dissolved, in the seconds of `Dissolve`. Nil before and after.
    var dissolveAge: TimeInterval? {
        guard stage == .emptying, let orbAge, orbAge >= 0 else { return nil }
        return orbAge
    }
    /// The same clock from the last thought until the night is over: negative while the stars still fall, and
    /// running on after the dissolve, so that what has faded away can never come back for a moment.
    var orbAge: TimeInterval? {
        dissolvesAt.map { (elapsed - $0) * Dissolve.pace(reduceMotion: reduceMotion) }
    }
    /// Seconds since the last thought left.
    var quiet: TimeInterval { emptiedAt.map { elapsed - $0 } ?? 0 }
    /// How long the pressed thought has been held, as a share of the time it takes to save it.
    var holdProgress: Double { pressedThought == nil ? 0 : min(1, (elapsed - thoughtPressedAt) / Self.saveThreshold) }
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
        if stage == .emptying, let journeyStartsAt, now >= journeyStartsAt + Dissolve.handoff { stage = .journey }
        if stage == .journey || stage == .rescue { advanceFarewell(now) }
        if stage == .waking, let wokeAt, now - wokeAt >= Waking.duration(reduceMotion: reduceMotion) {
            self.wokeAt = nil
            stage = .entrance
        }
        if !farewells.isEmpty { farewells.removeAll { now - $0.leftAt > Self.farewellDuration } }
        trails.removeAll { now - $0.leftAt > Fall(serial: $0.serial, reduceMotion: reduceMotion).ends }
    }

    /// Every step follows from the last one, so any gap leads to the right place.
    private func advanceFarewell(_ now: TimeInterval) {
        guard let worldReadyAt else { return }
        if farewell.stage == .resting, now >= worldReadyAt + Farewell.begins {
            farewell = Farewell(stage: .awaitingFirst, since: worldReadyAt + Farewell.begins)
        }
        if farewell.stage == .awaitingFirst, now >= farewell.since + Farewell.breath {
            letGo(at: farewell.since + Farewell.breath)
        }
        if farewell.stage == .releasing, now >= farewell.since + Farewell.releaseEnds {
            farewell = Farewell(stage: .awaitingLast, since: farewell.since + Farewell.releaseEnds)
        }
        if farewell.stage == .awaitingLast, now >= farewell.since + Farewell.breath {
            letGo(at: farewell.since + Farewell.breath)
        }
        if farewell.stage == .fading, now >= farewell.since + Farewell.fadeEnds { stage = .dark }
    }

    /// A tap need not wait for the breath to end.
    func exhale() {
        if stage == .journey || stage == .rescue { letGo(at: elapsed) }
    }

    /// The first breath lets the ring and the sleeper go, the second the lamp.
    private func letGo(at time: TimeInterval) {
        guard farewell.isWaiting else { return }
        farewell = Farewell(stage: farewell.stage == .awaitingFirst ? .releasing : .fading, since: time)
    }

    private func advanceThoughts(_ now: TimeInterval) {
        guard let enteredAt else { return }
        while firstThoughtsShown < dealt.count {
            let due = enteredAt + Passage.thoughtAppears(firstThoughtsShown, reduceMotion: reduceMotion)
            guard now >= due else { break }
            thoughts.append(Thought(id: UUID(), label: dealt[firstThoughtsShown],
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

    func resume() { timeline.resume() }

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
        dealt = dealThoughts()
        layout = ThoughtLayout()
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

    /// Keeps the stars between the top of the screen and the controls.
    func fitThoughts(in size: CGSize? = nil, above bottom: Double) {
        if acceptsThoughts { layout.fit(size: size ?? layout.size, floor: bottom, at: elapsed) }
    }

    func submit(_ text: String) -> Submission {
        guard stage == .thoughts else { return .unavailable }
        let label = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Thought.limit))
        guard !label.isEmpty else { return .empty }
        let taken = Set(thoughts.map(\.slot))
        guard let slot = layout.slots.indices.first(where: { !taken.contains($0) }) else { return .full }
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
        guard var departure = depart(id, isSaved: false) else { return }
        releases += 1
        departure.serial = releases
        trails.append(departure)
        tell(.released)
        beginEmptyingIfEmpty()
    }

    /// A thought that cannot be stored stays where it is.
    func keep(_ id: Thought.ID) {
        guard acceptsThoughts, let thought = thoughts.first(where: { $0.id == id }) else { return }
        guard saved.add(thought.label) else {
            if pressedThought == id { pressedThought = nil }
            return tell(.notSaved)
        }
        guard let departure = depart(id, isSaved: true) else { return }
        savedLights.append(departure)
        tell(.saved)
        beginEmptyingIfEmpty()
    }

    private func tell(_ kind: Notice) { notice = (kind, (notice?.number ?? 0) + 1) }

    private func depart(_ id: Thought.ID, isSaved: Bool) -> Departure? {
        guard acceptsThoughts, let index = thoughts.firstIndex(where: { $0.id == id }) else { return nil }
        if pressedThought == id { pressedThought = nil }
        let thought = thoughts.remove(at: index), now = elapsed
        let star = layout.star(of: thought, at: now, reduceMotion: reduceMotion)
        farewells.append((thought, star, now, isSaved))
        return Departure(id: id, star: star, leftAt: now)
    }

    /// Nothing can be added any more. The rest is decided here: every star finishes its fall,
    /// the orb dissolves, and the countdown carries on from the 10 it has become.
    private func beginEmptyingIfEmpty() {
        guard thoughts.isEmpty, firstThoughtsShown == dealt.count else { return }
        let lastGlow = trails.map { $0.leftAt + Fall(serial: $0.serial, reduceMotion: reduceMotion).ends }.max() ?? elapsed
        let start = max(lastGlow, elapsed + Dissolve.quiet(reduceMotion: reduceMotion))
        emptiedAt = elapsed
        dissolvesAt = start
        journeyStartsAt = start + Dissolve.ends / Dissolve.pace(reduceMotion: reduceMotion) - Dissolve.handoff
        stage = .emptying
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
        farewell = Farewell()
        world = nil
        thoughts = []
        farewells = []
        savedLights = []
        trails = []
        notice = nil
        dealt = []
        firstThoughtsShown = 0
        releases = 0
        enteredAt = nil
        emptiedAt = nil
        dissolvesAt = nil
        journeyStartsAt = nil
        rescuedAt = nil
    }

    #if DEBUG
    /// Starts inside the descent, for checking one moment without sitting through the rest.
    func jump(toJourney time: TimeInterval) {
        world = LaunchOptions.world ?? chooseWorld()
        enteredAt = elapsed - 10
        journeyStartsAt = elapsed - time
        stage = .journey
    }
    #endif
}
