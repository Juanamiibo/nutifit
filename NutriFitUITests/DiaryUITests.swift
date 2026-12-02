import XCTest

/// Phase 4: logging food in the diary through the real interface.
final class DiaryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLogAFoodChangeTheAmountAndKeepProfilesSeparate() {
        let app = XCUIApplication.launchWithProfile(named: "Juan")
        app.tabBars.firstMatch.buttons["Diary"].tap()

        // Add 150 g of raw chicken breast to lunch: 150 × 1.20 = 180 kcal.
        app.buttons["add-lunch"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("chicken breast")
        app.element(containing: "Chicken breast, skinless, raw").tap()
        app.buttons["quick-150"].tap()
        app.buttons["saveEntryButton"].tap()

        XCTAssertTrue(app.element(containing: "150 g").waitForExistence(timeout: 5), "Entry shows its amount")
        XCTAssertTrue(app.element(containing: "180 kcal").exists, "Entry shows its calories")
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "180")

        // Change the amount to 200 g: recalculated to 240 kcal.
        app.element(containing: "Chicken breast, skinless, raw").tap()
        app.buttons["quick-200"].tap()
        app.buttons["saveEntryButton"].tap()
        XCTAssertTrue(app.element(containing: "240 kcal").waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "240")

        // The previous day is empty.
        app.buttons["previousDayButton"].tap()
        XCTAssertTrue(app.staticTexts["dayTotalKcal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "0")
        app.buttons["nextDayButton"].tap()

        // A second profile sees an empty diary for the same day.
        app.tabBars.firstMatch.buttons["Profile"].tap()
        app.buttons["addProfileButton"].tap()
        let nameField = app.textFields["profileEditorNameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText("Dad")
        app.navigationBars.buttons["Save"].tap()
        app.element(containing: "Dad").tap()
        app.tabBars.firstMatch.buttons["Diary"].tap()
        XCTAssertTrue(app.staticTexts["dayTotalKcal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "0", "Dad does not see Juan's entries")
        XCTAssertFalse(app.element(containing: "Chicken breast").exists)
    }

    @MainActor
    func testLogARecipeAndACustomMeal() {
        let app = XCUIApplication.launchWithProfile()

        // A recipe with 450 kcal per serving.
        app.tabBars.firstMatch.buttons["Recipes"].tap()
        app.buttons["newRecipeButton"].firstMatch.tap()
        app.fill("recipeTitleField", with: "Lentil Stew")
        app.fill("caloriesField", with: "450")
        app.fill("proteinField", with: "25")
        app.fill("carbohydratesField", with: "60")
        app.fill("fatField", with: "10")
        app.buttons["saveRecipeButton"].tap()

        // Log 2 servings from the recipe detail: 900 kcal.
        app.staticTexts["Lentil Stew"].tap()
        app.buttons["addRecipeToDiaryButton"].tap()
        app.buttons["quick-2"].tap()
        app.buttons["saveEntryButton"].tap()

        // Custom meal of 500 kcal at dinner.
        app.tabBars.firstMatch.buttons["Diary"].tap()
        app.buttons["add-dinner"].tap()
        app.buttons["Custom"].tap()
        app.fill("customMealName", with: "Restaurant dinner")
        app.fill("customCalories", with: "500")
        app.fill("customProtein", with: "30")
        app.fill("customCarbohydrates", with: "40")
        app.fill("customFat", with: "20")
        app.buttons["addCustomMealButton"].tap()

        XCTAssertTrue(app.element(containing: "900 kcal").waitForExistence(timeout: 5), "2 servings of the recipe")
        XCTAssertTrue(app.element(containing: "Restaurant dinner").exists)
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "1,400", "Grouped like the rest of the app (en_US simulator)")
    }
}
