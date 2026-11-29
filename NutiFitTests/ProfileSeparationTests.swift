import XCTest
import SwiftData
@testable import NutiFit

/// Requirement 13.4: profiles never see each other's data.
/// Runs against a real (temporary) SwiftData container with the app's two-store layout.
@MainActor
final class ProfileSeparationTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var son: Profile!
    private var dad: Profile!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeTemporary()
        context = container.mainContext
        let profiles = ProfileRepository(context: context)
        son = try profiles.create(name: "Juan", goal: .muscleGain)
        dad = try profiles.create(name: "Dad", goal: .maintenance)
    }

    override func tearDown() async throws {
        container = nil
        context = nil
    }

    private let banana = FoodCatalog.bundled.food(withID: "banana")!

    func testOnlyTwoProfilesAllowed() {
        XCTAssertThrowsError(try ProfileRepository(context: context).create(name: "Third"))
    }

    func testDiariesDoNotMix() throws {
        let diary = DiaryRepository(context: context)
        try diary.log(.food(banana), quantity: 120, unit: .gram, meal: .breakfast, at: Date(), profileID: son.id)
        try diary.log(.food(banana), quantity: 200, unit: .gram, meal: .snack, at: Date(), profileID: dad.id)
        try diary.log(.quickAdd(Macros(energyKcal: 500, protein: 20, carbohydrates: 50, fat: 20)), quantity: 1, unit: .serving, meal: .dinner, at: Date(), profileID: dad.id)

        let today = NutritionAggregator.dayInterval(containing: Date(), calendar: .current)
        let sonEntries = diary.entries(profileID: son.id, in: today)
        let dadEntries = diary.entries(profileID: dad.id, in: today)
        XCTAssertEqual(sonEntries.count, 1)
        XCTAssertEqual(dadEntries.count, 2)
        XCTAssertTrue(sonEntries.allSatisfy { $0.profileID == son.id })
        XCTAssertTrue(dadEntries.allSatisfy { $0.profileID == dad.id })
        XCTAssertEqual(diary.totals(profileID: son.id, on: Date()).energyKcal, 89 * 1.2, accuracy: 1e-9)
        XCTAssertEqual(diary.totals(profileID: dad.id, on: Date()).energyKcal, 89 * 2 + 500, accuracy: 1e-9)
    }

    func testHistoryDoesNotMix() throws {
        let diary = DiaryRepository(context: context)
        let calendar = Calendar.current
        for offset in 0..<5 {
            let day = calendar.date(byAdding: .day, value: -offset, to: Date())!
            try diary.log(.quickAdd(Macros(energyKcal: 1000)), quantity: 1, unit: .serving, meal: .lunch, at: day, profileID: son.id)
        }
        try diary.log(.quickAdd(Macros(energyKcal: 2000)), quantity: 1, unit: .serving, meal: .lunch, at: Date(), profileID: dad.id)

        let month = NutritionAggregator.monthInterval(containing: Date(), calendar: calendar)
        let dadMonth = diary.series(profileID: dad.id, in: month).filter(\.hasEntries)
        XCTAssertEqual(dadMonth.count, 1)
        XCTAssertEqual(dadMonth.first?.macros.energyKcal, 2000)
    }

    func testWaterDoesNotMix() throws {
        let diary = DiaryRepository(context: context)
        try diary.addWater(500, at: Date(), profileID: son.id)
        try diary.addWater(250, at: Date(), profileID: dad.id)
        let today = NutritionAggregator.dayInterval(containing: Date(), calendar: .current)
        XCTAssertEqual(diary.water(profileID: son.id, in: today).map(\.milliliters), [500])
        XCTAssertEqual(diary.water(profileID: dad.id, in: today).map(\.milliliters), [250])
        XCTAssertThrowsError(try diary.addWater(0, at: Date(), profileID: son.id))
    }

    func testGoalsAndPreferencesAreIndependent() throws {
        let profiles = ProfileRepository(context: context)
        try profiles.updateTargets(son, goal: .muscleGain, calories: 2800, protein: 160, carbohydrates: 320, fat: 80)
        try profiles.updateTargets(dad, goal: .weightLoss, calories: 2000, protein: nil, carbohydrates: nil, fat: nil)
        son.dislikedFoods = ["Mushrooms"]
        dad.dietaryPreferences = ["Low sodium"]
        try context.save()

        XCTAssertEqual(son.calorieTarget, 2800)
        XCTAssertEqual(dad.calorieTarget, 2000)
        XCTAssertNil(dad.proteinTarget)
        XCTAssertEqual(son.goal, .muscleGain)
        XCTAssertEqual(dad.goal, .weightLoss)
        XCTAssertEqual(son.dislikedFoods, ["Mushrooms"])
        XCTAssertTrue(dad.dislikedFoods.isEmpty)
        XCTAssertTrue(son.dietaryPreferences.isEmpty)
        XCTAssertThrowsError(try profiles.updateTargets(son, goal: .maintenance, calories: -5, protein: nil, carbohydrates: nil, fat: nil))
        XCTAssertEqual(son.calorieTarget, 2800, "Invalid input must not change stored targets")
    }

    func testFavoritesAreIndependent() throws {
        let sync = LocalOnlyLibrarySync()
        let recipes = RecipeRepository(context: context, sync: sync)
        let recipe = try recipes.create(RecipeContent(title: "Shared Soup", servings: 2))
        try recipes.toggleFavorite(recipe.id, profileID: son.id)
        XCTAssertTrue(recipes.isFavorite(recipe.id, profileID: son.id))
        XCTAssertFalse(recipes.isFavorite(recipe.id, profileID: dad.id))
    }

    func testNotificationSettingsAreIndependent() throws {
        var settings = son.notificationSettings
        settings.mealRemindersEnabled = true
        son.notificationSettings = settings
        try context.save()
        XCTAssertTrue(son.notificationSettings.mealRemindersEnabled)
        XCTAssertFalse(dad.notificationSettings.anyEnabled)

        let sonPlan = NotificationPlanner.plan(profileID: son.id, settings: son.notificationSettings, todaySummary: nil, targets: nil, now: Date(), calendar: .current)
        let dadPlan = NotificationPlanner.plan(profileID: dad.id, settings: dad.notificationSettings, todaySummary: nil, targets: nil, now: Date(), calendar: .current)
        XCTAssertFalse(sonPlan.isEmpty)
        XCTAssertTrue(dadPlan.isEmpty)
    }

    func testSwitchingProfileResolvesTheOtherProfileOnly() {
        let defaults = UserDefaults(suiteName: "ProfileSeparationTests-\(UUID().uuidString)")!
        let session = ProfileSession(defaults: defaults)
        session.activate(son.id)
        XCTAssertEqual(session.resolve(in: [son, dad])?.id, son.id)
        session.activate(dad.id)
        XCTAssertEqual(session.resolve(in: [son, dad])?.id, dad.id)
        // The choice survives relaunch (new session object, same defaults).
        XCTAssertEqual(ProfileSession(defaults: defaults).activeProfileID, dad.id)
    }

    func testDeletingAProfileRemovesOnlyItsData() throws {
        let diary = DiaryRepository(context: context)
        try diary.log(.food(banana), quantity: 100, unit: .gram, meal: .breakfast, at: Date(), profileID: son.id)
        try diary.log(.food(banana), quantity: 100, unit: .gram, meal: .breakfast, at: Date(), profileID: dad.id)
        try diary.addWater(300, at: Date(), profileID: son.id)
        try diary.saveCustomMeal(name: "Usual", components: [MealComponent(item: .food(banana), quantity: 100, unit: .gram)], profileID: son.id)

        try ProfileRepository(context: context).delete(son)

        let remainingEntries = try context.fetch(FetchDescriptor<DiaryEntry>())
        XCTAssertEqual(remainingEntries.map(\.profileID), [dad.id])
        XCTAssertTrue(try context.fetch(FetchDescriptor<WaterEntry>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CustomMeal>()).isEmpty)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Profile>()).map(\.name), ["Dad"])
    }

    func testDiaryEntryKeepsSnapshotWhenRecipeChanges() throws {
        let sync = LocalOnlyLibrarySync()
        let recipes = RecipeRepository(context: context, sync: sync)
        var content = RecipeContent(title: "Oats", ingredients: [RecipeIngredient(name: "Oats", quantity: 100, unit: .gram, food: FoodCatalog.bundled.food(withID: "oats-rolled"))], servings: 1)
        let recipe = try recipes.create(content)
        let entry = try DiaryRepository(context: context).log(.recipe(RecipeSnapshot(recipeID: recipe.id, content: recipe.content)), quantity: 1, unit: .serving, meal: .breakfast, at: Date(), profileID: son.id)
        XCTAssertEqual(entry.energyKcal, 389, accuracy: 1e-9)

        content.ingredients[0].quantity = 50
        try recipes.update(recipe, with: content)
        XCTAssertEqual(entry.energyKcal, 389, accuracy: 1e-9, "History must not change when a recipe is edited")

        // Editing the amount recomputes from the stored snapshot.
        try DiaryRepository(context: context).update(entry, quantity: 0.5, unit: .serving, meal: .breakfast, at: entry.loggedAt)
        XCTAssertEqual(entry.energyKcal, 194.5, accuracy: 1e-9)
    }
}
