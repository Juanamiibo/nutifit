import XCTest

/// Phase 5: targets typed by the user, progress on Home and recipe suggestions.
final class GoalsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTargetsProgressAndSuggestions() {
        // At 20:00, with breakfast and lunch logged, the next meal is dinner.
        let app = XCUIApplication.launchWithProfile(environment: ["NUTRIFIT_NOW_HOUR": "20"])

        // Daily targets: 2000 kcal, 120 g protein.
        app.tabBars.firstMatch.buttons["Profile"].tap()
        let editGoals = app.buttons["editGoalsButton"]
        app.scrollUntilVisible(editGoals)
        editGoals.tap()
        app.fill("targetKcal", with: "2000")
        app.fill("targetProtein", with: "120")
        app.buttons["saveGoalsButton"].tap()
        // The Profile list is long: the Calories row may be above the visible area.
        XCTAssertTrue(app.buttons["editGoalsButton"].waitForExistence(timeout: 5))
        app.scrollUpUntilVisible(app.element(containing: "2000 kcal"))

        // A dinner recipe of 600 kcal per serving.
        app.tabBars.firstMatch.buttons["Recipes"].tap()
        app.buttons["newRecipeButton"].firstMatch.tap()
        app.fill("recipeTitleField", with: "Chicken and Rice")
        app.fill("caloriesField", with: "600")
        app.fill("proteinField", with: "40")
        app.fill("carbohydratesField", with: "60")
        app.fill("fatField", with: "20")
        app.buttons["saveRecipeButton"].tap()
        XCTAssertTrue(app.staticTexts["Chicken and Rice"].waitForExistence(timeout: 5))

        // Breakfast and lunch logged as custom meals: 1200 of 2000 kcal.
        app.tabBars.firstMatch.buttons["Diary"].tap()
        for (meal, kcal) in [("breakfast", "500"), ("lunch", "700")] {
            app.buttons["add-\(meal)"].tap()
            app.buttons["Custom"].tap()
            app.fill("customMealName", with: "Meal \(meal)")
            app.fill("customCalories", with: kcal)
            app.fill("customProtein", with: "40")
            app.fill("customCarbohydrates", with: "50")
            app.fill("customFat", with: "20")
            app.buttons["addCustomMealButton"].tap()
        }

        // Home shows progress, proposes dinner and suggests the recipe (600 kcal left for it).
        app.tabBars.firstMatch.buttons["Home"].tap()
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "1,200")
        XCTAssertTrue(app.element(containing: "800 kcal left of 2,000 kcal").exists)
        XCTAssertTrue(app.buttons["addNextMealButton"].label.contains("Add Dinner"))
        let idea = app.buttons["suggestion-dinner"].firstMatch
        app.scrollUntilVisible(idea)
        XCTAssertTrue(idea.label.contains("Chicken and Rice"))

        // Logging the suggestion adds it to dinner.
        idea.tap()
        app.buttons["saveEntryButton"].tap()
        XCTAssertTrue(app.staticTexts["dayTotalKcal"].waitForExistence(timeout: 5))
        app.scrollUpUntilVisible(app.staticTexts["dayTotalKcal"])
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "1,800")
    }
}
