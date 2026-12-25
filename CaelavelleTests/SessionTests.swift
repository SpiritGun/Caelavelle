import XCTest
@testable import Caelavelle

@MainActor
final class SessionTests: XCTestCase {
    private var now: TimeInterval = 0
    private var file = URL(fileURLWithPath: "/dev/null")

    private func makeSession() -> Session {
        now = 100
        file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("saved.json")
        return Session(clock: { [unowned self] in self.now }, saved: SavedThoughts(file: file),
                       dealThoughts: { ["Tomorrow", "Can I?", "Less time"] })
    }

    private func pass(_ seconds: TimeInterval, in session: Session) {
        now += seconds
        session.advance()
    }

    private func sessionWithThoughts() -> Session {
        let session = makeSession()
        session.enter()
        pass(4, in: session)
        return session
    }

    // MARK: Title

    func testReleaseJustUnderThresholdEnters() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 0.64)
        XCTAssertEqual(session.stage, .entering)
    }

    func testReleaseAtThresholdBeginsRescueOnly() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 0.65)
        XCTAssertEqual(session.stage, .rescue)
        XCTAssertNil(session.passage)
    }

    func testCancelledPressTakesNoPath() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressCancelled()
        session.pressEnded(at: 2)
        XCTAssertEqual(session.stage, .entrance)
    }

    func testOnlyTheFirstOfManyTapsCounts() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 0.1)
        pass(1, in: session)
        session.pressBegan(at: 1)
        session.pressEnded(at: 2)
        session.enter()
        session.beginRescue()
        XCTAssertEqual(session.stage, .entering)
        XCTAssertEqual(session.passage ?? 0, 1, accuracy: 1e-9)
    }

    func testPressureRisesSmoothlyAndClamps() {
        let session = makeSession()
        session.pressBegan(at: 10)
        XCTAssertEqual(session.pressure(at: 9), 0)
        XCTAssertEqual(session.pressure(at: 10.475), 0.5, accuracy: 1e-9)
        XCTAssertEqual(session.pressure(at: 60), 1)
    }

    // MARK: Thoughts

    func testFirstThoughtsAppearInOrderThenControls() {
        let session = makeSession()
        session.enter()
        pass(2.37, in: session)
        XCTAssertTrue(session.thoughts.isEmpty)
        pass(0.01, in: session)
        XCTAssertEqual(session.thoughts.map(\.label), ["Tomorrow"])
        pass(0.3, in: session)
        XCTAssertEqual(session.thoughts.map(\.label), ["Tomorrow", "Can I?", "Less time"])
        XCTAssertEqual(session.stage, .entering)
        XCTAssertEqual(Crossing.reveal(at: session.passage ?? 9, reduceMotion: false), 0, accuracy: 0.05)
        pass(1.3, in: session)
        XCTAssertEqual(session.stage, .thoughts)
    }

    func testReduceMotionRemovesTravelAndStillShowsEverything() {
        let session = makeSession()
        session.reduceMotion = true
        session.enter()
        pass(1.01, in: session)
        XCTAssertEqual(session.stage, .thoughts)
        XCTAssertEqual(session.depth, 0)
        XCTAssertEqual(session.thoughts.count, 3)
    }

    func testSubmittingTrimsLimitsAndFillsFreeSlots() {
        let session = sessionWithThoughts()
        XCTAssertEqual(session.submit("  \n "), .empty)
        XCTAssertEqual(session.submit("  👩‍👩‍👧 call  "), .accepted)
        XCTAssertEqual(session.thoughts.last?.label, "👩‍👩‍👧 call")
        XCTAssertEqual(session.submit(String(repeating: "a", count: 90)), .accepted)
        XCTAssertEqual(session.thoughts.last?.label.count, 48)
        for index in 0..<3 { XCTAssertEqual(session.submit("\(index)"), .accepted) }
        XCTAssertEqual(session.thoughts.count, 8)
        XCTAssertEqual(session.submit("ninth"), .full)
        XCTAssertEqual(Set(session.thoughts.map(\.slot)).count, 8)

        let second = session.thoughts[1]
        session.release(second.id)
        XCTAssertEqual(session.submit("reuses the slot"), .accepted)
        XCTAssertEqual(session.thoughts.last?.slot, second.slot)
    }

    func testQuickLiftReleasesAndForgets() {
        let session = sessionWithThoughts()
        let id = session.thoughts[0].id
        session.thoughtPressBegan(id)
        pass(0.5, in: session)
        session.thoughtPressEnded(id)
        XCTAssertEqual(session.thoughts.count, 2)
        XCTAssertEqual(session.trails.count, 1)
        XCTAssertTrue(session.saved.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(session.notice?.kind, .released)
        pass(0.9, in: session)
        XCTAssertTrue(session.farewells.isEmpty, "The words are forgotten once they have faded")
        pass(5, in: session)
        XCTAssertEqual(session.trails.count, 1, "Still glowing")
        pass(2, in: session)
        XCTAssertTrue(session.trails.isEmpty)
    }

    func testHoldSavesOnceAndNeverReleases() {
        let session = sessionWithThoughts()
        let id = session.thoughts[1].id
        session.thoughtPressBegan(id)
        pass(0.89, in: session)
        XCTAssertEqual(session.holdProgress, 1, accuracy: 1e-9)
        XCTAssertTrue(session.saved.items.isEmpty)
        pass(0.02, in: session)
        XCTAssertEqual(session.saved.items.map(\.text), ["Can I?"])
        session.thoughtPressEnded(id)
        session.release(id)
        session.keep(id)
        pass(1, in: session)
        XCTAssertEqual(session.saved.items.count, 1)
        XCTAssertEqual(session.savedLights.count, 1)
        XCTAssertEqual(session.notice?.kind, .saved)
        XCTAssertEqual(session.notice?.number, 1)
        XCTAssertTrue(session.trails.isEmpty)
        XCTAssertEqual(session.thoughts.count, 2)
    }

    func testInterruptedHoldLeavesTheThoughtInPlace() {
        let session = sessionWithThoughts()
        let id = session.thoughts[0].id
        session.thoughtPressBegan(id)
        pass(0.4, in: session)
        session.thoughtPressCancelled(id)
        session.thoughtPressEnded(id)
        pass(2, in: session)
        XCTAssertEqual(session.thoughts.count, 3)

        session.thoughtPressBegan(id)
        session.suspend()
        now += 50
        session.resume()
        session.advance()
        XCTAssertEqual(session.thoughts.count, 3)
        XCTAssertTrue(session.saved.items.isEmpty)
    }

    // MARK: Descent

    private func sessionInJourney() -> Session {
        let session = sessionWithThoughts()
        for thought in session.thoughts { session.release(thought.id) }
        return session
    }

    /// From releasing three thoughts at once until the countdown begins.
    private var emptying: TimeInterval {
        Fall(serial: 3, reduceMotion: false).ends + Dissolve.mistRises(reduceMotion: false)
            + Mist.rise(reduceMotion: false) + Title.launch(reduceMotion: false)
    }

    func testTheMistTheTitleAndTheTenFollowTheLastThought() {
        let session = sessionInJourney()
        XCTAssertEqual(session.stage, .emptying)
        XCTAssertEqual(session.submit("too late"), .unavailable)
        pass(Fall(serial: 3, reduceMotion: false).ends - 0.01, in: session)
        XCTAssertEqual(session.dissolveAge ?? 0, -0.01, accuracy: 1e-6)
        pass(0.02, in: session)
        XCTAssertTrue(session.trails.isEmpty, "Every light has finished its fall")
        pass(Dissolve.mistRises(reduceMotion: false) - 0.02, in: session)
        XCTAssertEqual(session.stage, .emptying)
        pass(0.02, in: session)
        XCTAssertEqual(session.stage, .falling)
        XCTAssertEqual(session.mistAge ?? -1, 0.01, accuracy: 1e-6)
        pass(Mist.rise(reduceMotion: false), in: session)
        XCTAssertEqual(session.titleAge ?? -1, 0.01, accuracy: 1e-6)
        XCTAssertEqual(Mist.up(at: session.mistAge ?? 0, reduceMotion: false), 1, "The change is hidden")
        pass(Title.launch(reduceMotion: false) - 0.02, in: session)
        XCTAssertEqual(session.stage, .falling)
        pass(0.02, in: session)
        XCTAssertEqual(session.stage, .journey)
        XCTAssertEqual(session.journeyTime ?? -1, 0.01, accuracy: 1e-6)

        // Nothing that has faded may come back while the controls are taken away.
        for _ in 0..<20 {
            XCTAssertEqual(Dissolve.captionOpacity(at: session.dissolveAge ?? 0), 0)
            XCTAssertEqual(Dissolve.savedLightOpacity(at: session.dissolveAge ?? 0), 0)
            pass(0.1, in: session)
        }
        XCTAssertNotNil(session.world)
    }

    /// From the last trail to black.
    private func letGo(in session: Session) {
        pass(emptying + Journey.ready + Farewell.begins + 0.1, in: session)
        exhaleTwice(in: session)
    }

    private func exhaleTwice(in session: Session) {
        XCTAssertEqual(session.farewell.stage, .awaitingFirst)
        session.exhale()
        XCTAssertEqual(session.farewell.stage, .releasing)
        session.exhale()
        XCTAssertEqual(session.farewell.stage, .releasing, "One breath cannot count twice")
        pass(Farewell.releaseEnds + 0.1, in: session)
        XCTAssertEqual(session.farewell.stage, .awaitingLast)
        XCTAssertEqual(session.visibility, Farewell.Visibility(body: 0, ringRelease: 1, bodyRelease: 1))
        session.exhale()
        pass(4.4, in: session)
        XCTAssertNotEqual(session.stage, .dark)
        pass(0.2, in: session)
    }

    func testTheLightFollowsEachBreathByItself() {
        let session = sessionInJourney()
        session.exhale()
        XCTAssertEqual(session.farewell.stage, .resting, "Nothing to let go of yet")
        pass(emptying + Journey.ready + Farewell.begins + 0.1, in: session)
        XCTAssertEqual(session.farewell.stage, .awaitingFirst)
        pass(9.8, in: session)
        XCTAssertEqual(session.farewell.stage, .awaitingFirst, "Time for one slow breath")
        pass(0.2, in: session)
        XCTAssertEqual(session.farewell.stage, .releasing)
        pass(Farewell.releaseEnds, in: session)
        XCTAssertEqual(session.farewell.stage, .awaitingLast)
        pass(Farewell.breath, in: session)
        XCTAssertEqual(session.farewell.stage, .fading)
        pass(Farewell.fadeEnds, in: session)
        XCTAssertEqual(session.stage, .dark)
    }

    func testTheMorningPageLeavesTheNightFromAnywhere() {
        let session = sessionInJourney()
        pass(100, in: session)
        session.returnToEntrance()
        XCTAssertEqual(session.stage, .entrance)
        XCTAssertNil(session.world)
        XCTAssertNil(session.journeyTime)
        session.enter()
        pass(4, in: session)
        XCTAssertEqual(session.thoughts.count, 3)
    }

    func testReleasingEverythingEarlyWaitsForAllThree() {
        let session = makeSession()
        session.enter()
        pass(2.4, in: session)
        session.release(session.thoughts[0].id)
        XCTAssertEqual(session.stage, .entering, "Two more are still on their way")
    }

    func testBackgroundWaitsBeforeTheDescentButNotDuringIt() {
        let session = sessionWithThoughts()
        let before = session.elapsed
        session.suspend()
        now += 600
        session.resume()
        XCTAssertEqual(session.elapsed, before, accuracy: 1e-9)

        for thought in session.thoughts { session.release(thought.id) }
        pass(20, in: session)
        XCTAssertEqual(session.stage, .falling)
        session.suspend()
        now += 3600
        session.resume()
        session.advance()
        XCTAssertEqual(session.stage, .dark, "A phone locked during the descent wakes to black, not a replay")
    }

    func testWakingResetsTheNightButKeepsSavedThoughts() {
        let session = sessionWithThoughts()
        session.keep(session.thoughts[0].id)
        for thought in session.thoughts { session.release(thought.id) }
        session.wake()
        XCTAssertEqual(session.stage, .emptying, "Only black can be woken")
        letGo(in: session)
        XCTAssertEqual(session.stage, .dark)

        session.wake()
        XCTAssertEqual(session.stage, .waking)
        XCTAssertEqual(session.wakeProgress, 0)
        session.enter()
        XCTAssertEqual(session.stage, .waking)
        pass(5.21, in: session)
        XCTAssertEqual(session.stage, .entrance)
        XCTAssertNil(session.wakeProgress)
        XCTAssertEqual(session.saved.items.count, 1)
        XCTAssertTrue(session.savedLights.isEmpty)

        session.enter()
        pass(4, in: session)
        XCTAssertEqual(session.thoughts.count, 3, "A second night starts fresh")
    }

    func testSavingEverythingAndReducedMotionAreShorter() {
        let session = sessionWithThoughts()
        for thought in session.thoughts { session.keep(thought.id) }
        pass(2.79, in: session)
        XCTAssertEqual(session.dissolveAge ?? 0, -0.01, accuracy: 1e-6)

        let calm = makeSession()
        calm.reduceMotion = true
        calm.enter()
        pass(1.1, in: calm)
        for thought in calm.thoughts { calm.release(thought.id) }
        pass(1.85 + 1.3 + 1.4 + 24.8 + 0.01, in: calm)
        XCTAssertEqual(calm.stage, .journey)
        XCTAssertEqual(calm.journeyTime ?? -1, 0.01, accuracy: 0.02)
    }

    func testRescueEndsInBlackAndReturns() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 1)
        XCTAssertEqual(session.crossing, 0)
        pass(Rescue.ready + Farewell.begins - 0.1, in: session)
        XCTAssertEqual(session.stage, .rescue)
        XCTAssertEqual(session.farewell.stage, .resting)
        XCTAssertNotNil(session.world)
        XCTAssertTrue(session.thoughts.isEmpty)
        XCTAssertNil(session.journeyTime)
        pass(0.2, in: session)
        exhaleTwice(in: session)
        XCTAssertEqual(session.stage, .dark)
        session.wake()
        pass(6, in: session)
        XCTAssertEqual(session.stage, .entrance)
        XCTAssertNil(session.rescueTime)
    }

    // MARK: Saving

    func testSavedThoughtsSurviveRelaunchAndClearingRemovesTheFile() {
        let session = sessionWithThoughts()
        session.keep(session.thoughts[0].id)
        session.keep(session.thoughts[0].id)

        let relaunched = SavedThoughts(file: file)
        XCTAssertEqual(relaunched.items.map(\.text), ["Tomorrow", "Can I?"])
        relaunched.clear(relaunched.items[0].id)
        XCTAssertEqual(SavedThoughts(file: file).items.map(\.text), ["Can I?"])
        relaunched.clear(relaunched.items[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(SavedThoughts(file: file).items.isEmpty)
    }

    func testUnwritableStorageIsReported() {
        let saved = SavedThoughts(file: URL(fileURLWithPath: "/dev/null/nowhere/saved.json"))
        XCTAssertFalse(saved.add("still here"))
        XCTAssertFalse(saved.isStoredOnDevice)
        XCTAssertTrue(saved.items.isEmpty)

        let session = Session(clock: { [unowned self] in self.now }, saved: saved, dealThoughts: { ["Tomorrow", "Can I?", "Less time"] })
        session.enter()
        pass(4, in: session)
        session.thoughtPressBegan(session.thoughts[0].id)
        pass(1, in: session)
        XCTAssertEqual(session.thoughts.count, 3, "The thought stays when it cannot be saved")
        XCTAssertNil(session.pressedThought)
        XCTAssertEqual(session.notice?.kind, .notSaved)
    }

    // MARK: Mornings

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        return calendar
    }

    func testTheNextMorningFollowsLocalTimeAndClockChanges() {
        let kolkata = calendar("Asia/Kolkata"), newYork = calendar("America/New_York")
        func morning(_ text: String, _ calendar: Calendar) -> String {
            let date = ISO8601DateFormatter().date(from: text) ?? .distantPast
            let next = Morning.next(after: date, calendar: calendar)
            XCTAssertEqual(calendar.component(.hour, from: next), 8)
            return Morning.day(of: next, calendar: calendar)
        }
        XCTAssertEqual(morning("2026-12-24T23:00:00+05:30", kolkata), "2026-12-25")
        XCTAssertEqual(morning("2026-12-25T03:00:00+05:30", kolkata), "2026-12-25", "3 AM belongs to the same morning")
        XCTAssertEqual(morning("2026-12-25T08:00:01+05:30", kolkata), "2026-12-26")
        XCTAssertEqual(morning("2026-03-07T23:00:00-05:00", newYork), "2026-03-08", "The night the clocks change")
    }

    func testOnlyThoughtsWhoseMorningHasComeAreDue() {
        let kolkata = calendar("Asia/Kolkata")
        var date = ISO8601DateFormatter().date(from: "2026-12-24T23:00:00+05:30") ?? .distantPast
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let saved = SavedThoughts(file: file, calendar: kolkata, date: { date })
        saved.add("first")
        date += 86_400
        saved.add("second")
        XCTAssertEqual(saved.due(on: "2026-12-25").map(\.text), ["first"])
        date += 9 * 3600
        XCTAssertEqual(saved.due(on: "2026-12-26").map(\.text), ["first", "second"], "Unfinished thoughts come back")
        saved.clear(saved.items[0].id)
        XCTAssertEqual(saved.due(on: "2026-12-26").map(\.text), ["second"])
    }
}
