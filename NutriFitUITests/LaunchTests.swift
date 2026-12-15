import XCTest

/// Launches the real app on the simulator with in-memory stores.
/// Phase 1 criterion: the app starts, creates data from the UI, and switches profiles.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NutriFitUITesting"]
        app.launch()
        return app
    }

    @MainActor
    func testFirstLaunchCreatesProfileAndShowsTheTabs() {
        let app = launchApp()

        let nameField = app.textFields["profileNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 60), "First-run setup should ask for a name")
        nameField.tap()
        nameField.typeText("Juan")
        app.buttons["createProfileButton"].tap()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        for tab in ["Home", "Recipes", "Plan", "Diary", "Profile"] {
            XCTAssertTrue(tabBar.buttons[tab].exists, "Missing tab \(tab)")
        }

        tabBar.buttons["Profile"].tap()
        XCTAssertTrue(app.staticTexts["This iPhone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Juan"].exists)
    }

    @MainActor
    func testOneProfilePerIPhoneCanBeRenamed() {
        let app = XCUIApplication.launchWithProfile(named: "Jorge")
        XCTAssertTrue(app.navigationBars["Hi, Jorge"].waitForExistence(timeout: 10))

        app.tabBars.firstMatch.buttons["Profile"].tap()
        XCTAssertTrue(app.staticTexts["This iPhone"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["addProfileButton"].exists, "Only one profile per iPhone")

        app.buttons["Edit"].firstMatch.tap()
        let editorField = app.textFields["profileEditorNameField"]
        XCTAssertTrue(editorField.waitForExistence(timeout: 5))
        // Put the cursor at the end, delete "Jorge" and type the new name.
        editorField.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        editorField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Juan")
        app.navigationBars.buttons["Save"].tap()

        app.tabBars.firstMatch.buttons["Home"].tap()
        XCTAssertTrue(app.navigationBars["Hi, Juan"].waitForExistence(timeout: 5))
    }
}
