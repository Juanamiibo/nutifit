import XCTest

/// Phase 3: match ingredients to catalog foods and use the calculated values.
final class RecipeNutritionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMatchIngredientsAndUseCalculatedValues() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Recipes"].tap()

        // Recipe with two ingredients and no nutrition entered.
        app.buttons["newRecipeButton"].firstMatch.tap()

        // Ingredients first, while no keyboard covers the lower part of the form.
        let ingredients = app.textViews["ingredientsEditor"]
        app.scrollUntilVisible(ingredients)
        ingredients.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Ingredients editor has focus")
        ingredients.typeText("150 g chicken breast\n100 g rice")

        // Back up to the title.
        let title = app.textFields["recipeTitleField"]
        var attempts = 6
        while !(title.exists && title.isHittable) && attempts > 0 {
            app.collectionViews.firstMatch.swipeDown()
            attempts -= 1
        }
        app.fill("recipeTitleField", with: "Chicken and Rice")
        app.buttons["saveRecipeButton"].tap()

        app.staticTexts["Chicken and Rice"].tap()
        XCTAssertTrue(app.staticTexts["Not entered"].waitForExistence(timeout: 5))

        // Match chicken: 150 g × 120 kcal/100 g = 180 kcal.
        let chickenRow = app.element(containing: "150 g chicken breast")
        app.scrollUntilVisible(chickenRow)
        chickenRow.tap()
        let chicken = app.element(containing: "Chicken breast, skinless, raw")
        XCTAssertTrue(chicken.waitForExistence(timeout: 5), "Catalog suggests the food; nothing is matched automatically")
        chicken.tap()
        XCTAssertTrue(app.element(containing: "= 180 kcal for this ingredient").waitForExistence(timeout: 5))

        // Match rice: 100 g × 365 kcal/100 g = 365 kcal.
        let riceRow = app.element(containing: "100 g rice")
        app.scrollUntilVisible(riceRow)
        riceRow.tap()
        let rice = app.element(containing: "Rice, white, raw")
        XCTAssertTrue(rice.waitForExistence(timeout: 5))
        rice.tap()
        XCTAssertTrue(app.element(containing: "= 365 kcal for this ingredient").waitForExistence(timeout: 5))

        // Calculation is complete and offered; the user applies it.
        let useCalculated = app.buttons["useCalculatedButton"]
        app.scrollUpUntilVisible(useCalculated)
        XCTAssertTrue(app.element(containing: "All ingredients have nutrition data.").exists, "Status is Complete")
        useCalculated.tap()

        // 1 serving: per serving and whole recipe are both 545 kcal.
        XCTAssertTrue(app.staticTexts["545 kcal"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["useCalculatedButton"].exists, "Already applied")
    }
}
