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

    /// Catches a shader that fails to compile at run time: the word must be a dark silhouette in a lit haze.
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
        let title = pixels[(width * 96)..<(width * 108)]
        let darkShare = Double(title.filter { $0 < 70 }.count) / Double(title.count)
        let brightest = pixels.max() ?? 0
        print("PIXELS dark title share \(darkShare), brightest \(brightest), corner \(pixels[0])")
        XCTAssertGreaterThan(darkShare, 0.15)
        XCTAssertLessThan(darkShare, 0.75)
        XCTAssertGreaterThan(brightest, 170)
        XCTAssertLessThan(pixels[0], 30)
    }

    func testTapThenHoldThenCancel() {
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        sleep(4)
        capture("entrance")
        expectDarkTitleInLight(XCUIScreen.main.screenshot().image)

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
