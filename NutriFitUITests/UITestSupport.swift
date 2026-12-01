import XCTest

extension XCUIApplication {
    /// Launches NutriFit with in-memory data and creates the first profile.
    @MainActor
    static func launchWithProfile(named name: String = "Juan") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NutriFitUITesting"]
        app.launch()
        let nameField = app.textFields["profileNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 15), "First-run setup should ask for a name")
        nameField.tap()
        nameField.typeText(name)
        app.buttons["createProfileButton"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    /// Types into the text field with the given accessibility identifier.
    @MainActor
    func fill(_ identifier: String, with text: String) {
        let field = textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Missing field \(identifier)")
        field.tap()
        field.typeText(text)
    }

    /// Swipes the first scrollable list up until `element` exists and is hittable.
    @MainActor
    func scrollUntilVisible(_ element: XCUIElement, attempts: Int = 6) {
        var remaining = attempts
        while !(element.exists && element.isHittable) && remaining > 0 {
            collectionViews.firstMatch.swipeUp()
            remaining -= 1
        }
        XCTAssertTrue(element.exists, "Element not found after scrolling")
    }

    /// First element of any type whose accessibility label contains `text`.
    /// (Buttons in lists merge their texts into one label.)
    @MainActor
    func element(containing text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
