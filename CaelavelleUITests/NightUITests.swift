import XCTest

final class NightUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: String...) {
        app.launchArguments = ["-freshStart"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private var diamond: XCUICoordinate {
        element("moon").coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.427))
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Catches a shader that fails to compile at run time: the title must be a dark silhouette in a lit haze.
    private func expectDarkTitleInLight(_ image: UIImage) {
        let width = 100, height = 200
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let source = image.cgImage,
              let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return XCTFail("No readable screenshot")
        }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Rows spanning the letters, away from the screen edges.
        let title = pixels[(width * 84)..<(width * 122)]
        let darkShare = Double(title.filter { $0 < 110 }.count) / Double(title.count)
        let brightest = pixels.max() ?? 0
        print("PIXELS dark title share \(darkShare), brightest \(brightest), corner \(pixels[0])")
        XCTAssertGreaterThan(darkShare, 0.04)
        XCTAssertLessThan(darkShare, 0.5)
        XCTAssertGreaterThan(brightest, 170)
        XCTAssertLessThan(pixels[0], 90)
    }

    func testTheTitleStandsDarkAgainstTheLight() {
        launch("-journeyTime", "-24")
        sleep(3)
        capture("title")
        expectDarkTitleInLight(XCUIScreen.main.screenshot().image)
    }

    func testANightFromTheMoonToTheCountdown() {
        launch()
        XCTAssertTrue(element("moon").waitForExistence(timeout: 10))
        sleep(4)
        capture("moon")

        // Pressing and sliding well away does nothing.
        diamond.press(forDuration: 0.2, thenDragTo: element("moon").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertFalse(element("Tomorrow").waitForExistence(timeout: 4))

        diamond.tap()
        for thought in ["Tomorrow", "Can I?", "Less time"] {
            XCTAssertTrue(element(thought).waitForExistence(timeout: 8), "Missing: \(thought)")
        }

        let field = app.textFields["thought-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Call mum")
        element("add-thought").tap()
        XCTAssertTrue(element("Call mum").waitForExistence(timeout: 3))
        sleep(2)
        capture("thoughts")

        element("Call mum").press(forDuration: 1.2)
        XCTAssertTrue(element("Call mum").waitForNonExistence(withTimeout: 3))
        for thought in ["Tomorrow", "Can I?", "Less time"] { element(thought).tap() }
        XCTAssertTrue(field.waitForNonExistence(withTimeout: 4))
        XCTAssertTrue(element("caption").waitForExistence(timeout: 2))
        capture("empty")
        XCTAssertTrue(element("caption").waitForNonExistence(withTimeout: 60))
        capture("countdown")
    }

    func testRest() {
        launch("-journeyTime", "113")
        sleep(4)
        capture("rest")
    }

    func testTwoBreathsLeadToBlackAndBackToTheMoon() {
        launch("-journeyTime", "156")
        let exhale = element("exhale")
        XCTAssertTrue(exhale.waitForExistence(timeout: 10))
        capture("farewell")
        exhale.tap()
        XCTAssertTrue(exhale.waitForNonExistence(withTimeout: 5))
        XCTAssertTrue(exhale.waitForExistence(timeout: 20))
        capture("lamp")
        exhale.tap()
        let black = element("return")
        XCTAssertTrue(black.waitForExistence(timeout: 10))
        black.tap()
        XCTAssertTrue(element("moon").waitForExistence(timeout: 10))
    }

    func testSoundsOpenAndClose() {
        launch()
        XCTAssertTrue(element("sounds").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'morning'")).firstMatch.exists)
        element("sounds").tap()
        XCTAssertTrue(element("use-for-journey").waitForExistence(timeout: 5))
        sleep(1)
        capture("sounds")
        element("use-for-journey").tap()
        XCTAssertTrue(element("use-for-journey").waitForNonExistence(withTimeout: 5))
    }

    func testHoldTakesTheQuietPath() {
        launch()
        XCTAssertTrue(element("moon").waitForExistence(timeout: 10))
        sleep(1)
        diamond.press(forDuration: 1.2)
        XCTAssertFalse(element("Tomorrow").waitForExistence(timeout: 6))
        capture("rescue")
    }
}
