#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 2: recipe library on top of SwiftData.
@MainActor
@Suite("Recipe library", .serialized)
struct RecipeLibraryTests {
    private let stewNutrition = RecipeNutrition(
        values: Nutrients(energyKcal: 1800, protein: 100, carbohydrates: 240, fat: 40),
        basis: .wholeRecipe
    )

    private func stewDraft() -> RecipeDraft {
        RecipeDraft(
            title: "Lentil stew",
            summary: "Hearty winter stew",
            category: .meals,
            mealType: .lunch,
            servings: 4,
            prepMinutes: 45,
            prepMethod: .thermomix,
            ingredients: IngredientLineParser.parseList("300 g lentils\n1 chorizo\n2 carrots\n1 tbsp olive oil"),
            instructions: "Cook everything for 40 minutes.",
            nutrition: stewNutrition,
            source: "https://example.com/lentils",
            notes: "Better the next day",
            isFavorite: false,
            imageData: Data([0xFF, 0xD8, 0xFF])
        )
    }

    private func ingredientCount(_ context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<RecipeIngredient>())
    }

    @Test func everyFieldIsStoredAndReadBack() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try store.create(stewDraft())

        let loaded = try #require(try store.recipe(id: recipe.id))
        let expected = try stewDraft().validated()
        #expect(loaded.draft == expected)
        #expect(loaded.ingredientLines.map(\.text) == ["300 g lentils", "1 chorizo", "2 carrots", "1 tbsp olive oil"])
        #expect(loaded.facts.nutritionPerServing == Nutrients(energyKcal: 450, protein: 25, carbohydrates: 60, fat: 10))
    }

    @Test func editingReplacesIngredientsWithoutLeavingOrphans() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try store.create(stewDraft())
        #expect(try ingredientCount(stack.context) == 4)

        var edited = recipe.draft
        edited.title = "Lentil stew (light)"
        edited.ingredients = IngredientLineParser.parseList("250 g lentils\n3 carrots")
        edited.servings = 2
        try store.update(recipe, with: edited)

        let loaded = try #require(try store.recipe(id: recipe.id))
        #expect(loaded.title == "Lentil stew (light)")
        #expect(loaded.ingredientLines.map(\.text) == ["250 g lentils", "3 carrots"])
        #expect(try ingredientCount(stack.context) == 2)
        // Whole-recipe nutrition: totals unchanged, per serving recalculated.
        #expect(loaded.nutrition?.total(servings: loaded.servings) == stewNutrition.values)
        #expect(loaded.facts.nutritionPerServing?.energyKcal == 900)
    }

    @Test func invalidEditLeavesRecipeUnchanged() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try store.create(stewDraft())
        var bad = recipe.draft
        bad.servings = 0
        #expect(throws: NutriFitError.self) { try store.update(recipe, with: bad) }
        #expect(try store.recipe(id: recipe.id)?.servings == 4)
    }

    @Test func deletingARecipeDeletesItsIngredients() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try store.create(stewDraft())
        try store.create(RecipeDraft(title: "Pancakes", ingredients: IngredientLineParser.parseList("2 eggs\n200 ml milk")))
        #expect(try ingredientCount(stack.context) == 6)

        try store.delete(recipe)
        #expect(try store.count() == 1)
        #expect(try ingredientCount(stack.context) == 2)
    }

    @Test func favoritesToggle() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let recipe = try store.create(stewDraft())
        try store.create(RecipeDraft(title: "Pancakes"))

        var favorites = RecipeFilter()
        favorites.scope = .favorites
        #expect(try store.recipes(matching: favorites).isEmpty)

        try store.setFavorite(recipe, true)
        #expect(try store.recipes(matching: favorites).map(\.title) == ["Lentil stew"])

        try store.setFavorite(recipe, false)
        #expect(try store.recipes(matching: favorites).isEmpty)
    }

    @Test func storeFiltersCombine() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        try store.create(stewDraft())
        try store.create(RecipeDraft(
            title: "Protein pancakes", category: .breakfasts, mealType: .breakfast, servings: 2, prepMinutes: 15,
            ingredients: IngredientLineParser.parseList("2 eggs\n40 g oats"),
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 380, protein: 30, carbohydrates: 35, fat: 12), basis: .perServing)
        ))
        try store.create(RecipeDraft(title: "Untitled soup"))

        var filter = RecipeFilter()
        filter.maxCaloriesPerServing = 400
        #expect(try store.recipes(matching: filter).map(\.title) == ["Protein pancakes"])

        filter = RecipeFilter()
        filter.searchText = "lentils"
        #expect(try store.recipes(matching: filter).map(\.title) == ["Lentil stew"])

        filter = RecipeFilter()
        filter.prepMethod = .thermomix
        filter.maxPrepMinutes = 60
        filter.minProteinPerServing = 20
        #expect(try store.recipes(matching: filter).map(\.title) == ["Lentil stew"])
    }

    @Test func duplicatesAreDetectedButNeverMergedOrBlocked() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let original = try store.create(stewDraft())

        var copy = stewDraft()
        copy.title = "  LENTIL STEW "
        #expect(try store.possibleDuplicates(of: copy).map(\.id) == [original.id])

        // The user decides to save anyway: both recipes exist, untouched.
        let second = try store.create(copy)
        #expect(try store.count() == 2)
        #expect(original.title == "Lentil stew")
        #expect(second.title == "LENTIL STEW")

        // Editing a recipe never flags itself.
        #expect(try store.possibleDuplicates(of: original.draft, excluding: original.id).map(\.id) == [second.id])
        #expect(try store.possibleDuplicates(of: RecipeDraft(title: "Pancakes")).isEmpty)
    }

    @Test func recipesSurviveReopeningTheStores() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let id: UUID
        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            let store = RecipeStore(context: stack.context)
            let recipe = try store.create(stewDraft())
            try store.setFavorite(recipe, true)
            id = recipe.id
        }

        let reopened = try TestStack(location: .onDisk(directory: directory))
        let recipe = try #require(try RecipeStore(context: reopened.context).recipe(id: id))
        var expected = try stewDraft().validated()
        expected.isFavorite = true
        #expect(recipe.draft == expected)
    }
}
#endif
