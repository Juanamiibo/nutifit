import XCTest

/// Plan recipes for the week and shop from the list they need.
final class PlanUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPlannedRecipesBecomeAShoppingList() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Recipes"].tap()

        // A recipe for 1 serving with two ingredients.
        app.buttons["newRecipeButton"].firstMatch.tap()
        let ingredients = app.textViews["ingredientsEditor"]
        app.scrollUntilVisible(ingredients)
        ingredients.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Ingredients editor has focus")
        ingredients.typeText("200 g chicken breast\n1 onion")
        let title = app.textFields["recipeTitleField"]
        var attempts = 6
        while !(title.exists && title.isHittable) && attempts > 0 {
            app.collectionViews.firstMatch.swipeDown()
            attempts -= 1
        }
        app.fill("recipeTitleField", with: "Chicken")
        app.buttons["saveRecipeButton"].tap()
        XCTAssertTrue(app.staticTexts["Chicken"].waitForExistence(timeout: 5))

        // Plan it twice on Monday.
        app.tabBars.firstMatch.buttons["Plan"].tap()
        for _ in 1...2 {
            let add = app.buttons["plan-add-0"]
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            // The recipe list of the sheet, not the plan behind it.
            let recipe = app.collectionViews.buttons.matching(NSPredicate(format: "label == %@", "Chicken")).firstMatch
            XCTAssertTrue(recipe.waitForExistence(timeout: 5))
            recipe.tap()
            let save = app.buttons["savePlannedMeal"]
            XCTAssertTrue(save.waitForExistence(timeout: 5))
            save.tap()
            XCTAssertTrue(app.element(containing: "Dinner · 1 serving").waitForExistence(timeout: 5))
        }

        // Both are added up: 2 × 200 g.
        app.buttons["Shopping List"].tap()
        let chicken = app.buttons["shopping-chicken breast"]
        XCTAssertTrue(chicken.waitForExistence(timeout: 5))
        XCTAssertTrue(chicken.label.contains("400 g"), "Got: \(chicken.label)")
        XCTAssertTrue(app.buttons["shopping-onion"].label.contains("2"))

        // Bought: it moves to its own section.
        chicken.tap()
        // (iOS shows list headers in capitals, also in their label.)
        let gotIt = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Got It (1)")).firstMatch
        XCTAssertTrue(gotIt.waitForExistence(timeout: 5))

        // Another week is empty.
        app.buttons["nextWeekButton"].tap()
        XCTAssertTrue(app.staticTexts["Nothing to Buy"].waitForExistence(timeout: 5))
    }
}
