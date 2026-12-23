import XCTest
@testable import Snoozmos

@MainActor
final class SessionTests: XCTestCase {
    private var now: TimeInterval = 0

    private func makeSession() -> Session {
        now = 100
        return Session(clock: { [unowned self] in self.now })
    }

    func testReleaseJustUnderThresholdEnters() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 0.64)
        XCTAssertEqual(session.stage, .entering)
        XCTAssertEqual(session.outcomeCount, 1)
    }

    func testReleaseAtThresholdBeginsRescueOnly() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressEnded(at: 0.65)
        XCTAssertEqual(session.stage, .rescue)
        XCTAssertEqual(session.lastOutcome, .rescue)
        XCTAssertEqual(session.outcomeCount, 1)
    }

    func testCancelTakesNoPath() {
        let session = makeSession()
        session.pressBegan(at: 0)
        session.pressCancelled()
        session.pressEnded(at: 2)
        XCTAssertEqual(session.stage, .entrance)
        XCTAssertEqual(session.lastOutcome, .cancelled)
        XCTAssertEqual(session.outcomeCount, 1)
    }

    func testRapidRepeatIsIgnoredUntilEntranceReturns() {
        let session = makeSession()
        for start in stride(from: 0.0, to: 1.0, by: 0.2) {
            session.pressBegan(at: start)
            session.pressEnded(at: start + 0.1)
        }
        session.beginRescue()
        XCTAssertEqual(session.stage, .entering)
        XCTAssertEqual(session.outcomeCount, 1)

        now += Session.temporaryReturnDelay + 0.01
        session.advance()
        XCTAssertEqual(session.stage, .entrance)
        session.pressBegan(at: 5)
        session.pressEnded(at: 6)
        XCTAssertEqual(session.stage, .rescue)
    }

    func testBackgroundTimeDoesNotElapseAndCancelsAPress() {
        let session = makeSession()
        now += 3
        session.pressBegan(at: now)
        session.suspend()
        session.suspend()
        now += 600
        XCTAssertEqual(session.elapsed, 3, accuracy: 1e-9)
        session.resume()
        session.resume()
        now += 1
        XCTAssertEqual(session.elapsed, 4, accuracy: 1e-9)
        XCTAssertEqual(session.stage, .entrance)
        XCTAssertEqual(session.pressure(at: now), 0)
    }

    func testPressureRisesSmoothlyAndClamps() {
        let session = makeSession()
        session.pressBegan(at: 10)
        XCTAssertEqual(session.pressure(at: 9), 0)
        XCTAssertEqual(session.pressure(at: 10.475), 0.5, accuracy: 1e-9)
        XCTAssertEqual(session.pressure(at: 60), 1)
    }
}
