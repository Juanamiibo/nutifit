import XCTest

/// Phase 2: the recipe library used through the real interface.
final class RecipeLibraryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func createRecipe(in app: XCUIApplication, title: String, calories: String? = nil) {
        app.buttons["newRecipeButton"].firstMatch.tap()
        app.fill("recipeTitleField", with: title)
        if let calories {
            app.fill("caloriesField", with: calories)
            app.fill("proteinField", with: "30")
            app.fill("carbohydratesField", with: "40")
            app.fill("fatField", with: "12,5")
        }
        app.buttons["saveRecipeButton"].tap()
    }

    @MainActor
    func testCreateViewFavoriteSearchAndDeleteARecipe() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Recipes"].tap()

        createRecipe(in: app, title: "Lentil Stew", calories: "450")
        let row = app.staticTexts["Lentil Stew"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The new recipe appears in the list")
        XCTAssertTrue(app.staticTexts["450 kcal · 30.0 g protein"].exists, "Row shows nutrition per serving")

        // Detail and favorite.
        row.tap()
        XCTAssertTrue(app.staticTexts["Per Serving"].waitForExistence(timeout: 5))
        app.buttons["favoriteButton"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Favorites scope shows it; Breakfasts does not.
        app.buttons["scope-favorites"].tap()
        XCTAssertTrue(app.staticTexts["Lentil Stew"].waitForExistence(timeout: 5))
        app.buttons["scope-breakfasts"].tap()
        XCTAssertTrue(app.staticTexts["No Matching Recipes"].waitForExistence(timeout: 5))
        app.buttons["scope-all"].tap()

        // Search.
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("pizza")
        XCTAssertTrue(app.staticTexts["No Matching Recipes"].waitForExistence(timeout: 5))
        search.buttons.firstMatch.tap() // clear text
        XCTAssertTrue(app.staticTexts["Lentil Stew"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()

        // Delete with confirmation.
        app.staticTexts["Lentil Stew"].swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.sheets.buttons["Delete"].exists ? app.sheets.buttons["Delete"] : app.buttons["Delete"].firstMatch
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No Recipes Yet"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDuplicateWarningLetsTheUserSaveAnyway() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Recipes"].tap()

        createRecipe(in: app, title: "Lentil Stew")
        XCTAssertTrue(app.staticTexts["Lentil Stew"].waitForExistence(timeout: 5))

        createRecipe(in: app, title: "lentil stew")
        XCTAssertTrue(app.navigationBars["Possible Duplicate"].waitForExistence(timeout: 5), "Duplicate warning is shown")
        app.buttons["saveAnywayButton"].tap()

        XCTAssertTrue(app.staticTexts["lentil stew"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Lentil Stew"].exists, "The existing recipe is untouched")
    }
}
