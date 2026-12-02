#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 5: independent goals and preferences, suggestions, Thermomix migration.
@MainActor
@Suite("Profile goals data", .serialized)
struct ProfileGoalsDataTests {
    private let day = DayKey.today()

    @Test func goalsAndPreferencesAreIndependentPerProfile() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context)
        let juan = try profiles.create(name: "Juan")
        let dad = try profiles.create(name: "Dad")

        try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2600, protein: 150, carbohydrates: 300, fat: 80), preferences: " High protein ", dislikedFoods: "mushrooms,  olives ,")
        try profiles.updateGoals(dad, goal: .maintenance, targets: NutritionTargets(energyKcal: 2100), preferences: "", dislikedFoods: "")

        #expect(juan.goal == .muscleGain)
        #expect(juan.targets == NutritionTargets(energyKcal: 2600, protein: 150, carbohydrates: 300, fat: 80))
        #expect(juan.preferences == "High protein")
        #expect(juan.dislikedList == ["mushrooms", "olives"])
        #expect(dad.goal == .maintenance)
        #expect(dad.targets == NutritionTargets(energyKcal: 2100))
        #expect(dad.dislikedList.isEmpty)
    }

    @Test func invalidTargetsAreRejectedWithoutChanges() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context)
        let juan = try profiles.create(name: "Juan")
        #expect(throws: NutriFitError.self) {
            try profiles.updateGoals(juan, goal: .weightLoss, targets: NutritionTargets(energyKcal: -100), preferences: "", dislikedFoods: "")
        }
        #expect(juan.goal == .maintenance)
        #expect(juan.targets.isEmpty)
    }

    @Test func goalsSurviveReopening() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id: UUID
        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            let profiles = ProfileStore(context: stack.context)
            let juan = try profiles.create(name: "Juan")
            try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2600, protein: 150), preferences: "x", dislikedFoods: "olives")
            id = juan.id
        }
        let reopened = try TestStack(location: .onDisk(directory: directory))
        let juan = try #require(try ProfileStore(context: reopened.context).profile(id: id))
        #expect(juan.targets == NutritionTargets(energyKcal: 2600, protein: 150))
        #expect(juan.dislikedList == ["olives"])
    }

    @Test func legacyThermomixCategoryBecomesAMethod() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let old = Recipe(title: "Old Thermomix soup")
        old.categoryRaw = RecipeCategory.legacyThermomixRawValue
        stack.context.insert(old)
        try stack.context.save()
        try store.create(RecipeDraft(title: "Normal", category: .dinners))

        #expect(try store.migrateLegacyThermomixCategory() == 1)
        #expect(old.category == .meals)
        #expect(old.prepMethod == .thermomix)
        #expect(try store.migrateLegacyThermomixCategory() == 0, "Running again changes nothing")
    }

    @Test func suggestionsUseTargetsDiaryLibraryAndDislikes() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context)
        let juan = try profiles.create(name: "Juan")
        try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2000, protein: 120, carbohydrates: 220, fat: 70), preferences: "", dislikedFoods: "mushrooms")

        let recipes = RecipeStore(context: stack.context)
        let fits = try recipes.create(RecipeDraft(title: "Chicken and rice", mealType: .dinner, nutrition: RecipeNutrition(values: Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20), basis: .perServing)))
        try recipes.create(RecipeDraft(title: "Mushroom risotto", ingredients: IngredientLineParser.parseList("200 g mushrooms\n80 g rice"), nutrition: RecipeNutrition(values: Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20), basis: .perServing)))
        try recipes.create(RecipeDraft(title: "No data"))

        let diary = DiaryStore(context: stack.context, profileID: juan.id)
        try diary.add(name: "Breakfast", mealType: .breakfast, nutrients: Nutrients(energyKcal: 500, protein: 30, carbohydrates: 60, fat: 15), on: day)
        try diary.add(name: "Lunch", mealType: .lunch, nutrients: Nutrients(energyKcal: 700, protein: 50, carbohydrates: 80, fat: 25), on: day)

        let groups = try #require(MealSuggestionService.groups(profile: juan, entries: try diary.entries(on: day), recipes: try recipes.allRecipes()))
        #expect(groups.map(\.meal) == [.snack, .dinner])
        let dinner = try #require(groups.first { $0.meal == .dinner })
        #expect(abs(dinner.budget.energyKcal - 600) < 1e-9)
        #expect(dinner.suggestions.first?.id == fits.id)
        #expect(!dinner.suggestions.contains { $0.title == "Mushroom risotto" }, "Disliked food excluded")

        // Without a calorie target there are no suggestions.
        let dad = try profiles.create(name: "Dad")
        #expect(MealSuggestionService.groups(profile: dad, entries: [], recipes: try recipes.allRecipes()) == nil)
    }
}
#endif
