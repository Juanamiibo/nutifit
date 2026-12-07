import XCTest

/// Phase 7 (first mechanism): paste a recipe's text, review it, save it.
final class ImportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPastedTextIsReviewedBeforeSaving() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Recipes"].tap()
        app.buttons["importRecipeButton"].tap()

        let editor = app.textViews["importTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Lentejas con chorizo\nPara 4 personas\nIngredientes\n300 g lentejas\n1 chorizo\nPreparación\nCocina todo 40 minutos.")
        app.buttons["reviewImportButton"].tap()

        // The editor opens prefilled; nothing is saved yet.
        let title = app.textFields["recipeTitleField"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Lentejas con chorizo")
        XCTAssertTrue(app.element(containing: "To check or complete: Nutrition").exists, "Missing fields are reported")
        XCTAssertTrue(app.element(containing: "Servings: 4").exists)

        app.buttons["saveRecipeButton"].tap()
        XCTAssertTrue(app.staticTexts["Lentejas con chorizo"].waitForExistence(timeout: 5), "Saved only after Save")
    }
}
