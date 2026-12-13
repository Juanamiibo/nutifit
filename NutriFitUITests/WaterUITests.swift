import XCTest

/// Phase 8: optional water tracking, and correcting water logged by mistake.
final class WaterUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testWaterCanBeLoggedAndCorrected() {
        let app = XCUIApplication.launchWithProfile()
        XCTAssertFalse(app.staticTexts["waterTotal"].exists, "Water is off by default")

        // Turn water tracking on in Profile.
        app.tabBars.firstMatch.buttons["Profile"].tap()
        let toggle = app.switches["trackWaterToggle"]
        app.scrollUntilVisible(toggle)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(app.element(containing: "Daily Goal").waitForExistence(timeout: 5))

        // Log 500 ml twice on Home: 1,000 ml.
        app.tabBars.firstMatch.buttons["Home"].tap()
        let add500 = app.buttons["water-500"]
        app.scrollUntilVisible(add500)
        add500.tap()
        add500.tap()
        XCTAssertTrue(app.staticTexts["waterTotal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["waterTotal"].label, "1,000 ml")

        // Adjust in steps: −100 ml, −100 ml, +50 ml = 850 ml.
        let minus100 = app.buttons["water-minus-100"]
        app.scrollUntilVisible(minus100)
        minus100.tap()
        minus100.tap()
        app.buttons["water-plus-50"].tap()
        app.scrollUpUntilVisible(app.staticTexts["waterTotal"])
        XCTAssertEqual(app.staticTexts["waterTotal"].label, "850 ml")

        // +100 ml, then −50 ml: 900 ml.
        app.scrollUntilVisible(app.buttons["water-plus-100"])
        app.buttons["water-plus-100"].tap()
        app.buttons["water-minus-50"].tap()
        app.scrollUpUntilVisible(app.staticTexts["waterTotal"])
        XCTAssertEqual(app.staticTexts["waterTotal"].label, "900 ml")
    }
}
