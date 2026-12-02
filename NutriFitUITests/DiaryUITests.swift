import XCTest

/// Phase 4: logging food in the diary through the real interface.
final class DiaryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLogACustomMealChangeTheAmountAndKeepProfilesSeparate() {
        let app = XCUIApplication.launchWithProfile(named: "Juan")
        app.tabBars.firstMatch.buttons["Diary"].tap()

        // A custom meal of 180 kcal at lunch. Recipes is the default kind.
        app.buttons["add-lunch"].tap()
        XCTAssertTrue(app.buttons["Recipes"].waitForExistence(timeout: 5))
        app.buttons["Custom"].tap()
        app.fill("customMealName", with: "Grilled chicken")
        app.fill("customCalories", with: "180")
        app.fill("customProtein", with: "34")
        app.fill("customCarbohydrates", with: "0")
        app.fill("customFat", with: "4")
        app.buttons["addCustomMealButton"].tap()

        XCTAssertTrue(app.element(containing: "1 serving").waitForExistence(timeout: 5), "Entry shows its amount")
        XCTAssertTrue(app.element(containing: "180 kcal").exists, "Entry shows its calories")
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "180")

        // Change the amount to 2 servings: recalculated to 360 kcal.
        app.element(containing: "Grilled chicken").tap()
        app.buttons["quick-2"].tap()
        app.buttons["saveEntryButton"].tap()
        XCTAssertTrue(app.element(containing: "360 kcal").waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "360")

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
        XCTAssertFalse(app.element(containing: "Grilled chicken").exists)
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
