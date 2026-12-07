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
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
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
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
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
            let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
            let juan = try profiles.create(name: "Juan")
            try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2600, protein: 150), preferences: "x", dislikedFoods: "olives")
            id = juan.id
        }
        let reopened = try TestStack(location: .onDisk(directory: directory))
        let juan = try #require(try ProfileStore(context: reopened.context).profile(id: id))
        #expect(juan.targets == NutritionTargets(energyKcal: 2600, protein: 150))
        #expect(juan.dislikedList == ["olives"])
    }

    @Test func legacyRecipesGetMealTagsAndMethod() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        func legacy(_ title: String, category: String, mealType: String?) -> Recipe {
            let recipe = Recipe(title: title)
            recipe.categoryRaw = category
            recipe.mealTypeRaw = mealType
            recipe.fieldsVersion = 0
            stack.context.insert(recipe)
            return recipe
        }
        let soup = legacy("Old Thermomix soup", category: RecipeCategory.legacyThermomixRawValue, mealType: "dinner")
        let oats = legacy("Old oats", category: "breakfasts", mealType: nil)
        try stack.context.save()
        let new = try store.create(RecipeDraft(title: "New", meals: [.snack]))

        #expect(try store.migrateLegacyFields() == 2)
        #expect(soup.prepMethod == .thermomix)
        #expect(soup.meals == [.dinner])
        #expect(oats.meals == [.breakfast])
        #expect(new.meals == [.snack], "New recipes are left alone")
        #expect(try store.migrateLegacyFields() == 0, "Running again changes nothing")
    }

    @Test func suggestionsUseTargetsDiaryLibraryAndDislikes() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        let juan = try profiles.create(name: "Juan")
        try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2000, protein: 120, carbohydrates: 220, fat: 70), preferences: "", dislikedFoods: "mushrooms")

        let recipes = RecipeStore(context: stack.context)
        let fits = try recipes.create(RecipeDraft(title: "Chicken and rice", meals: [.dinner], nutrition: RecipeNutrition(values: Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20), basis: .perServing)))
        try recipes.create(RecipeDraft(title: "Mushroom risotto", ingredients: IngredientLineParser.parseList("200 g mushrooms\n80 g rice"), nutrition: RecipeNutrition(values: Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20), basis: .perServing)))
        try recipes.create(RecipeDraft(title: "No data"))

        let diary = DiaryStore(context: stack.context, profileID: juan.id)
        try diary.add(name: "Breakfast", mealType: .breakfast, nutrients: Nutrients(energyKcal: 500, protein: 30, carbohydrates: 60, fat: 15), on: day)
        try diary.add(name: "Lunch", mealType: .lunch, nutrients: Nutrients(energyKcal: 700, protein: 50, carbohydrates: 80, fat: 25), on: day)

        // At 20:00 with breakfast and lunch logged, the next meal is dinner
        // (snack time 17:30 is more than 90 minutes ago).
        var calendar = Calendar.current
        calendar.timeZone = .current
        let evening = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day.startDate())!
        let proposal = try #require(MealSuggestionService.nextMeal(profile: juan, entries: try diary.entries(on: day), recipes: try recipes.allRecipes(), at: evening))
        #expect(proposal.meal == .dinner)
        #expect(abs((proposal.budget?.energyKcal ?? 0) - 600) < 1e-9, "Dinner share of the 800 kcal left (snack and dinner remain)")
        #expect(proposal.suggestions.first?.id == fits.id)
        #expect(!proposal.suggestions.contains { $0.title == "Mushroom risotto" }, "Disliked food excluded")

        // Without a calorie target the meal is still proposed, without recipe ideas.
        let dad = try profiles.create(name: "Dad")
        let plain = try #require(MealSuggestionService.nextMeal(profile: dad, entries: [], recipes: try recipes.allRecipes(), at: evening))
        #expect(plain.budget == nil)
        #expect(plain.suggestions.isEmpty)
    }
}
#endif
