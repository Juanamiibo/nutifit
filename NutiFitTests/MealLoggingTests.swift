import XCTest
import SwiftData
@testable import NutiFit

/// Iteration 1: logging a meal item by item, and "Recent" foods.
@MainActor
final class MealLoggingTests: XCTestCase {
    // The container must be kept alive: a ModelContext doesn't retain it.
    private var container: ModelContainer!
    private var context: ModelContext!
    private var profileID: UUID!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeTemporary()
        context = container.mainContext
        profileID = try ProfileRepository(context: context).create(name: "Juan").id
    }

    private func food(_ id: String) -> FoodItem { FoodCatalog.bundled.food(withID: id)! }

    func testSeveralItemsGoIntoTheSameMeal() throws {
        let diary = DiaryRepository(context: context)
        let now = Date()
        try diary.log(.food(food("chicken-breast-raw")), quantity: 100, unit: .gram, meal: .lunch, at: now, profileID: profileID)
        try diary.log(.food(food("broccoli-boiled")), quantity: 20, unit: .gram, meal: .lunch, at: now, profileID: profileID)
        try diary.log(.food(food("rice-white-cooked")), quantity: 100, unit: .gram, meal: .lunch, at: now, profileID: profileID)

        let lunch = diary.entries(profileID: profileID, in: NutritionAggregator.dayInterval(containing: now, calendar: .current))
            .filter { $0.meal == .lunch }
        XCTAssertEqual(lunch.count, 3)
        // 120 + 7 + 130 kcal
        XCTAssertEqual(lunch.reduce(0) { $0 + $1.energyKcal }, 120 + 7 + 130, accuracy: 1e-9)
    }

    func testRecentItemsAreDistinctNewestFirstWithLastAmount() throws {
        let diary = DiaryRepository(context: context)
        let base = Date(timeIntervalSinceNow: -3600)
        try diary.log(.food(food("banana")), quantity: 1, unit: .piece, meal: .breakfast, at: base, profileID: profileID)
        try diary.log(.food(food("yogurt-greek-nonfat")), quantity: 125, unit: .gram, meal: .breakfast, at: base.addingTimeInterval(60), profileID: profileID)
        try diary.log(.food(food("banana")), quantity: 2, unit: .piece, meal: .snack, at: base.addingTimeInterval(120), profileID: profileID)

        let recent = diary.recentItems(profileID: profileID)
        XCTAssertEqual(recent.map(\.name), ["Banana, raw", "Greek yogurt, plain, nonfat"], "Each food once, most recent first")
        XCTAssertEqual(recent.first?.quantity, 2, "The last amount used is remembered")
        XCTAssertEqual(recent.first?.unit, .piece)
    }

    func testRecentItemsBelongToTheProfile() throws {
        let other = try ProfileRepository(context: context).create(name: "Dad").id
        try DiaryRepository(context: context).log(.food(food("banana")), quantity: 1, unit: .piece, meal: .snack, at: Date(), profileID: other)
        XCTAssertTrue(DiaryRepository(context: context).recentItems(profileID: profileID).isEmpty)
    }
}
