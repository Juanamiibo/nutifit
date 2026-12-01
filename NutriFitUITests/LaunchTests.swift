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
    func testFirstLaunchCreatesProfileAndShowsTheFourTabs() {
        let app = launchApp()

        let nameField = app.textFields["profileNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 15), "First-run setup should ask for a name")
        nameField.tap()
        nameField.typeText("Juan")
        app.buttons["createProfileButton"].tap()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        for tab in ["Home", "Recipes", "Diary", "Profile"] {
            XCTAssertTrue(tabBar.buttons[tab].exists, "Missing tab \(tab)")
        }

        tabBar.buttons["Profile"].tap()
        XCTAssertTrue(app.staticTexts["Active profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Juan"].exists)
    }

    @MainActor
    func testAddingAndSwitchingProfiles() {
        let app = launchApp()

        let nameField = app.textFields["profileNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 15))
        nameField.tap()
        nameField.typeText("Juan")
        app.buttons["createProfileButton"].tap()

        app.tabBars.firstMatch.buttons["Profile"].tap()
        let addButton = app.buttons["addProfileButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let editorField = app.textFields["profileEditorNameField"]
        XCTAssertTrue(editorField.waitForExistence(timeout: 5))
        editorField.typeText("Dad")
        app.navigationBars.buttons["Save"].tap()

        // Two profiles is the maximum: the add button disappears.
        let dadRow = app.buttons["Dad"]
        XCTAssertTrue(dadRow.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["addProfileButton"].exists)

        // Switching rebuilds the tabs for Dad and keeps the Profile tab selected.
        dadRow.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        app.tabBars.firstMatch.buttons["Home"].tap()
        XCTAssertTrue(app.navigationBars["Hi, Dad"].waitForExistence(timeout: 5))
    }
}
