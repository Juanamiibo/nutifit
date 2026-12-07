import XCTest

/// Phase 6: week history built from the diary, averages over logged days only.
final class HistoryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func addCustom(_ app: XCUIApplication, kcal: String) {
        app.buttons["add-lunch"].tap()
        app.buttons["Custom"].tap()
        app.fill("customMealName", with: "Meal \(kcal)")
        app.fill("customCalories", with: kcal)
        app.fill("customProtein", with: "30")
        app.fill("customCarbohydrates", with: "50")
        app.fill("customFat", with: "20")
        app.buttons["addCustomMealButton"].tap()
        XCTAssertTrue(app.element(containing: "Meal \(kcal)").waitForExistence(timeout: 5))
    }

    @MainActor
    func testWeekAveragesLoggedDaysAndOpensADay() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Diary"].tap()

        // 700 kcal yesterday and 500 kcal today.
        app.buttons["previousDayButton"].tap()
        addCustom(app, kcal: "700")
        app.buttons["nextDayButton"].tap()
        addCustom(app, kcal: "500")

        // Week: 2 of 7 days logged, average 600 kcal (empty days are not counted as 0).
        app.buttons["Week"].tap()
        XCTAssertTrue(app.otherElements["historyChart"].waitForExistence(timeout: 5) || app.element(containing: "days logged").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(containing: "2 of 7 days logged").exists)
        let average = app.element(containing: "600 kcal")
        app.scrollUntilVisible(average)
        XCTAssertTrue(average.exists, "Average of the logged days only")

        // Tapping yesterday in the list opens that day.
        let yesterday = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "700 kcal")).firstMatch
        app.scrollUntilVisible(yesterday)
        yesterday.tap()
        XCTAssertTrue(app.staticTexts["dayTotalKcal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["dayTotalKcal"].label, "700")
    }
}
