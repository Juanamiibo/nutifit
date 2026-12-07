#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 4: logging foods, recipes and custom meals in the diary.
@MainActor
@Suite("Diary logging data", .serialized)
struct DiaryLoggingDataTests {
    private let day = DayKey(rawValue: 20261202)!
    private let chicken = FoodCatalog.food(id: "usda:171077")!   // 120 kcal / 100 g
    private let rice = FoodCatalog.food(id: "usda:168878")!      // cooked, 130 kcal / 100 g

    /// Keeps the container alive for the whole test: a ModelContext does not
    /// retain its container, and SwiftData traps if it is released early.
    @MainActor
    private struct Fixture {
        let stack: TestStack
        let profile: Profile
        var context: ModelContext { stack.context }
        var diary: DiaryStore { DiaryStore(context: stack.context, profileID: profile.id) }

        init() throws {
            stack = try TestStack()
            profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
        }
    }

    @Test func loggingAFoodStoresAmountNutrientsAndSource() throws {
        let f = try Fixture()
        let diary = f.diary
        defer { withExtendedLifetime(f) {} }
        let entry = try diary.log(.food(chicken), name: chicken.name, quantity: 150, unit: "g", mealType: .lunch, on: day)
        #expect(entry.nutrients.energyKcal == 180)
        #expect(entry.amountText == "150 g")
        #expect(entry.source == .food(chicken))
        #expect(entry.status == .complete)
    }

    @Test func changingTheAmountRecalculatesAndCanMoveTheEntry() throws {
        let f = try Fixture()
        let diary = f.diary
        defer { withExtendedLifetime(f) {} }
        let entry = try diary.log(.food(chicken), name: "Chicken", quantity: 150, unit: "g", mealType: .lunch, on: day)
        try diary.changeAmount(entry, quantity: 200, unit: "g", mealType: .dinner, day: day.adding(days: -1))
        #expect(entry.nutrients.energyKcal == 240)
        #expect(entry.nutrients.protein == 45)
        #expect(entry.mealType == .dinner)
        #expect(try diary.entries(on: day).isEmpty)
        #expect(try diary.entries(on: day.adding(days: -1)).count == 1)
        // An impossible amount is rejected and nothing changes.
        #expect(throws: NutriFitError.self) { try diary.changeAmount(entry, quantity: 2, unit: "piece") }
        #expect(entry.nutrients.energyKcal == 240)
    }

    @Test func recipeEntriesDoNotChangeWhenTheRecipeChanges() throws {
        let f = try Fixture()
        let stack = f.stack
        let diary = f.diary
        defer { withExtendedLifetime(f) {} }
        let recipes = RecipeStore(context: stack.context)
        let recipe = try recipes.create(RecipeDraft(
            title: "Lentil stew",
            servings: 4,
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 1800, protein: 100, carbohydrates: 240, fat: 40), basis: .wholeRecipe)
        ))
        let perServing = try #require(recipe.facts.nutritionPerServing)
        let entry = try diary.log(
            .recipe(id: recipe.id, title: recipe.title, perServing: perServing, status: recipe.appliedCalculationStatus),
            name: recipe.title, quantity: 1.5, unit: "serving", mealType: .lunch, on: day
        )
        #expect(entry.nutrients.energyKcal == 675)

        // The other user edits and then deletes the recipe: the diary keeps its values
        // and the amount can still be changed.
        var edited = recipe.draft
        edited.servings = 2
        try recipes.update(recipe, with: edited)
        try recipes.delete(recipe)
        #expect(entry.nutrients.energyKcal == 675)
        try diary.changeAmount(entry, quantity: 2, unit: "serving")
        #expect(entry.nutrients.energyKcal == 900)
    }

    @Test func customMealsAndDailySummary() throws {
        let f = try Fixture()
        let diary = f.diary
        defer { withExtendedLifetime(f) {} }
        try diary.log(.food(chicken), name: "Chicken", quantity: 150, unit: "g", mealType: .lunch, on: day)
        try diary.log(.food(rice), name: "Rice", quantity: 200, unit: "g", mealType: .lunch, on: day)
        try diary.add(name: "Restaurant dinner", mealType: .dinner, nutrients: Nutrients(energyKcal: 800, protein: 35, carbohydrates: 70, fat: 40), on: day)
        try diary.log(.food(chicken), name: "Chicken", quantity: 100, unit: "g", mealType: .lunch, on: day.adding(days: 1))

        let summary = try diary.summary(on: day)
        #expect(summary.total(for: .lunch).energyKcal == 180 + 260)
        #expect(summary.total(for: .dinner).energyKcal == 800)
        #expect(summary.total(for: .breakfast) == .zero)
        #expect(summary.total.energyKcal == 1240)
        #expect(summary.entryCount == 3)
    }

    @Test func summariesAreSeparatedByProfile() throws {
        let f = try Fixture()
        let stack = f.stack
        let juanDiary = f.diary
        defer { withExtendedLifetime(f) {} }
        let dad = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Dad")
        let dadDiary = DiaryStore(context: stack.context, profileID: dad.id)
        try juanDiary.log(.food(chicken), name: "Chicken", quantity: 150, unit: "g", mealType: .lunch, on: day)
        #expect(try dadDiary.summary(on: day).entryCount == 0)
        let juanEntry = try #require(try juanDiary.entries(on: day).first)
        #expect(throws: NutriFitError.self) { try dadDiary.changeAmount(juanEntry, quantity: 1, unit: "g") }
        #expect(juanEntry.nutrients.energyKcal == 180)
    }

    @Test func loggedEntriesSurviveReopening() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let profileID: UUID
        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            profileID = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan").id
            try DiaryStore(context: stack.context, profileID: profileID)
                .log(.food(chicken), name: "Chicken", quantity: 150, unit: "g", mealType: .lunch, on: day)
        }

        let reopened = try TestStack(location: .onDisk(directory: directory))
        let diary = DiaryStore(context: reopened.context, profileID: profileID)
        let entry = try #require(try diary.entries(on: day).first)
        #expect(entry.source == .food(chicken))
        try diary.changeAmount(entry, quantity: 300, unit: "g")
        #expect(entry.nutrients.energyKcal == 360)
    }
}
#endif
