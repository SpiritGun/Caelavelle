import XCTest

final class EntranceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    private var title: XCUIElement { app.descendants(matching: .any)["sleep"].firstMatch }

    private func expectReadout(_ text: String, line: UInt = #line) {
        let match = app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5), "Missing: \(text)", line: line)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTapThenHoldThenCancel() {
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        sleep(4)
        capture("entrance")

        let word = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
        word.tap()
        expectReadout("Debug 1 · tap, would enter")
        sleep(2)

        word.press(forDuration: 1.2)
        expectReadout("Debug 2 · hold, would begin rescue")
        capture("hold")
        sleep(3)

        let away = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92))
        word.press(forDuration: 0.2, thenDragTo: away)
        expectReadout("Debug 3 · cancelled")
        sleep(3)
        capture("after")
    }
}
