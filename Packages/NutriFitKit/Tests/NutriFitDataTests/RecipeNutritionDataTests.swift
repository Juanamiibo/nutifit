#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 3: ingredient matching and calculated nutrition stored with recipes.
@MainActor
@Suite("Recipe nutrition data", .serialized)
struct RecipeNutritionDataTests {
    private let chicken = FoodCatalog.food(id: "usda:171077")!   // 120 kcal / 100 g
    private let rice = FoodCatalog.food(id: "usda:168877")!      // 365 kcal / 100 g
    private let oil = FoodCatalog.food(id: "usda:171413")!       // 884 kcal / 100 g

    private func makeRecipe(_ store: RecipeStore, nutrition: RecipeNutrition? = nil) throws -> Recipe {
        try store.create(RecipeDraft(
            title: "Chicken and rice",
            servings: 2,
            ingredients: IngredientLineParser.parseList("300 g chicken breast\n150 g rice\n1 tbsp olive oil\nSalt to taste"),
            nutrition: nutrition
        ))
    }

    @Test func matchingIngredientsDrivesTheCalculation() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        let ingredients = recipe.sortedIngredients

        #expect(recipe.calculation?.status == .partial)
        #expect(recipe.calculation?.pendingCount == 4)

        try store.link(ingredients[0], to: chicken)
        try store.link(ingredients[1], to: rice)
        let calculation = try #require(recipe.calculation)
        #expect(calculation.status == .partial, "Oil and salt are still pending")
        #expect(abs(calculation.total.energyKcal - (360 + 547.5)) < 1e-9)

        // Matching does not touch the stored (manual) nutrition.
        #expect(recipe.nutrition == nil)
        #expect(recipe.nutritionSource == .manual)
    }

    @Test func applyingTheCalculationStoresExactTotalsAndStatus() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        let ingredients = recipe.sortedIngredients
        try store.link(ingredients[0], to: chicken)
        try store.link(ingredients[1], to: rice)
        try store.link(ingredients[2], to: oil)

        try store.applyCalculation(to: recipe)
        let expectedTotal = 360 + 547.5 + 15 * oil.densityGramsPerMl! * 8.84
        #expect(recipe.nutritionSource == .calculated)
        #expect(recipe.appliedCalculationStatus == .partial, "Salt has no quantity")
        #expect(recipe.nutrition?.basis == .wholeRecipe)
        #expect(abs(recipe.nutrition!.values.energyKcal - expectedTotal) < 1e-9)
        #expect(abs(recipe.facts.nutritionPerServing!.energyKcal - expectedTotal / 2) < 1e-9)
    }

    @Test func manualValuesAreNeverOverwrittenAutomatically() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let manual = RecipeNutrition(values: Nutrients(energyKcal: 1000, protein: 80, carbohydrates: 100, fat: 30), basis: .wholeRecipe)
        let recipe = try makeRecipe(store, nutrition: manual)
        try store.link(recipe.sortedIngredients[0], to: chicken)
        #expect(recipe.nutrition == manual)
        #expect(recipe.nutritionSource == .manual)
    }

    @Test func editingKeepsMatchesAndCalculatedValues() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        try store.link(recipe.sortedIngredients[0], to: chicken)
        try store.link(recipe.sortedIngredients[1], to: rice)
        try store.applyCalculation(to: recipe)
        let calculated = recipe.nutrition

        // Change the title and the chicken quantity, rename the rice line.
        var draft = recipe.draft
        draft.title = "Chicken with brown rice"
        draft.ingredients = IngredientLineParser.parseList("400 g chicken breast\n150 g brown rice\n1 tbsp olive oil")
        try store.update(recipe, with: draft)

        let lines = recipe.sortedIngredients
        #expect(lines[0].food?.id == chicken.id, "Same name: match kept")
        #expect(lines[1].food == nil, "Renamed ingredient: match removed")
        #expect(abs(lines[0].nutrition.nutrients!.energyKcal - 480) < 1e-9, "New quantity used")
        // Stored values are untouched until the user applies the calculation again.
        #expect(recipe.nutrition == calculated)
        #expect(recipe.nutritionSource == .calculated)
    }

    @Test func typingNewValuesMakesThemManual() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        try store.link(recipe.sortedIngredients[0], to: chicken)
        try store.applyCalculation(to: recipe)

        var draft = recipe.draft
        draft.nutrition = RecipeNutrition(values: Nutrients(energyKcal: 500, protein: 40, carbohydrates: 50, fat: 10), basis: .perServing)
        try store.update(recipe, with: draft)
        #expect(recipe.nutritionSource == .manual)
        #expect(recipe.appliedCalculationStatus == nil)
    }

    @Test func applyingWithoutAnyMatchIsRejected() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        #expect(throws: NutriFitError.self) { try store.applyCalculation(to: recipe) }
        #expect(recipe.nutrition == nil)
    }

    @Test func unlinkAndManualFood() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try makeRecipe(store)
        let salt = recipe.sortedIngredients[3]

        let custom = try Food.manual(name: "Homemade stock", basis: .per100ml, per100: Nutrients(energyKcal: 10, protein: 1, carbohydrates: 0.5, fat: 0.3))
        try store.link(salt, to: custom)
        #expect(salt.food == custom)
        try store.link(salt, to: nil)
        #expect(salt.food == nil)
    }

    @Test func matchesSurviveReopeningTheStores() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let id: UUID
        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            let store = RecipeStore(context: stack.context)
            let recipe = try makeRecipe(store)
            try store.link(recipe.sortedIngredients[0], to: chicken)
            try store.applyCalculation(to: recipe)
            id = recipe.id
        }

        let reopened = try TestStack(location: .onDisk(directory: directory))
        let recipe = try #require(try RecipeStore(context: reopened.context).recipe(id: id))
        #expect(recipe.sortedIngredients[0].food == chicken)
        #expect(recipe.nutritionSource == .calculated)
        #expect(recipe.nutrition?.values.energyKcal == 360)
    }
}
#endif
