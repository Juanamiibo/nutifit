#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Create, read, update and delete recipes of the shared library, plus favorites,
/// filtering and duplicate detection.
@MainActor
public struct RecipeStore {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// All recipes, alphabetically.
    public func allRecipes() throws -> [Recipe] {
        try context.fetchOrThrow(FetchDescriptor<Recipe>(), "load the recipes").sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    public func recipe(id: UUID) throws -> Recipe? {
        var descriptor = FetchDescriptor<Recipe>(predicate: #Predicate<Recipe> { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetchOrThrow(descriptor, "load the recipe").first
    }

    public func count() throws -> Int {
        try context.countOrThrow(FetchDescriptor<Recipe>(), "count the recipes")
    }

    /// Recipes matching search, scope and filters, sorted by title.
    public func recipes(matching filter: RecipeFilter) throws -> [Recipe] {
        try allRecipes().matching(filter)
    }

    /// Existing recipes that may be the same as `draft`.
    /// - Parameter excludedID: the recipe being edited, which is not its own duplicate.
    public func possibleDuplicates(of draft: RecipeDraft, excluding excludedID: UUID? = nil) throws -> [Recipe] {
        let candidate = RecipeFacts(id: excludedID ?? UUID(), draft: draft)
        let recipes = try allRecipes()
        let matches = Set(DuplicateDetector.possibleDuplicates(of: candidate, in: recipes.map(\.facts)).map(\.id))
        return recipes.filter { matches.contains($0.id) }
    }

    @discardableResult
    public func create(_ draft: RecipeDraft) throws -> Recipe {
        try create(draft, id: UUID())
    }

    /// Creates a recipe with a given ID. Recipe Builder files keep their ID, so
    /// the same file imported twice is recognised instead of duplicated.
    @discardableResult
    public func create(_ draft: RecipeDraft, id: UUID) throws -> Recipe {
        let valid = try draft.validated()
        if try recipe(id: id) != nil {
            throw NutriFitError.invalidInput(field: "Recipe", reason: "It is already in the recipe library.")
        }
        let recipe = Recipe(id: id)
        context.insert(recipe)
        recipe.apply(valid)
        replaceIngredients(of: recipe, with: valid.ingredients)
        try context.saveOrRollback("save the recipe")
        return recipe
    }

    /// Saves an edited recipe. Ingredient food matches are kept for ingredients
    /// whose name did not change. Changing the nutrition values makes them manual.
    public func update(_ recipe: Recipe, with draft: RecipeDraft) throws {
        try ensureExists(recipe)
        let valid = try draft.validated()
        let previousNutrition = recipe.nutrition
        recipe.apply(valid)
        if valid.nutrition != previousNutrition {
            recipe.nutritionSourceRaw = RecipeNutritionSource.manual.rawValue
            recipe.calculationStatusRaw = nil
        }
        replaceIngredients(of: recipe, with: valid.ingredients)
        recipe.markChanged()
        try context.saveOrRollback("save the recipe")
    }

    /// Matches an ingredient to a food (a copy of the food is stored with it), or
    /// removes the match when `food` is nil. The stored recipe nutrition does not
    /// change: the user applies the new calculation explicitly.
    public func link(_ ingredient: RecipeIngredient, to food: Food?) throws {
        guard ingredient.modelContext != nil, !ingredient.isDeleted, let recipe = ingredient.recipe else {
            throw NutriFitError.notFound(item: "ingredient")
        }
        try ensureExists(recipe)
        do {
            ingredient.foodJSON = try food?.encoded()
        } catch {
            throw NutriFitError(error, operation: "save the food match")
        }
        recipe.markChanged()
        try context.saveOrRollback("save the food match")
    }

    /// Replaces the recipe nutrition with the calculation from its ingredients
    /// (as whole-recipe totals) and records its status. Only on the user's request.
    public func applyCalculation(to recipe: Recipe) throws {
        try ensureExists(recipe)
        guard let calculation = recipe.calculation, calculation.pendingCount < calculation.results.count else {
            throw NutriFitError.invalidInput(
                field: "Nutrition",
                reason: "No ingredient has nutrition data yet. Match the ingredients to foods first."
            )
        }
        let total = calculation.total
        recipe.energyKcal = total.energyKcal
        recipe.protein = total.protein
        recipe.carbohydrates = total.carbohydrates
        recipe.fat = total.fat
        recipe.nutritionBasisRaw = NutritionBasis.wholeRecipe.rawValue
        recipe.nutritionSourceRaw = RecipeNutritionSource.calculated.rawValue
        recipe.calculationStatusRaw = calculation.status.rawValue
        recipe.markChanged()
        try context.saveOrRollback("save the calculated nutrition")
    }

    /// Brings recipes saved by earlier versions up to date: their category and
    /// meal type become meal tags, and a Thermomix category becomes the
    /// preparation method. Safe to run at every launch; returns how many changed.
    @discardableResult
    public func migrateLegacyFields() throws -> Int {
        let current = Recipe.currentFieldsVersion
        let recipes = try context.fetchOrThrow(
            FetchDescriptor<Recipe>(predicate: #Predicate<Recipe> { $0.fieldsVersion < current }),
            "update the recipes"
        )
        guard !recipes.isEmpty else { return 0 }
        for recipe in recipes {
            if recipe.categoryRaw == RecipeCategory.legacyThermomixRawValue, recipe.prepMethodRaw == nil {
                recipe.prepMethodRaw = PrepMethod.thermomix.rawValue
            }
            if recipe.mealTagsRaw.isEmpty {
                recipe.mealTagsRaw = MealTags.encode(
                    RecipeCategory.legacyMealTags(categoryRaw: recipe.categoryRaw, mealTypeRaw: recipe.mealTypeRaw)
                )
            }
            recipe.fieldsVersion = current
            recipe.syncChanged = true
        }
        try context.saveOrRollback("update the recipes")
        return recipes.count
    }

    public func setFavorite(_ recipe: Recipe, _ isFavorite: Bool) throws {
        try ensureExists(recipe)
        recipe.isFavorite = isFavorite
        recipe.markChanged()
        try context.saveOrRollback("update the favorite")
    }

    /// Deletes the recipe and its ingredients. Diary entries keep their own copy of
    /// the nutrients, so past days are not affected.
    public func delete(_ recipe: Recipe) throws {
        try ensureExists(recipe)
        if recipe.syncBaseJSON != nil {
            // Already shared: leave a tombstone so the deletion reaches the other iPhone.
            context.insert(DeletedRecipe(id: recipe.id, syncBaseJSON: recipe.syncBaseJSON))
        }
        context.delete(recipe)
        try context.saveOrRollback("delete the recipe")
    }

    private func replaceIngredients(of recipe: Recipe, with lines: [IngredientLine]) {
        // Keep the food match of ingredients whose name is unchanged (quantity may differ).
        var matches: [String: Data] = [:]
        for old in recipe.ingredients ?? [] {
            if let foodJSON = old.foodJSON {
                matches[Validation.comparisonKey(old.name)] = foodJSON
            }
            context.delete(old)
        }
        let new = lines.enumerated().map { position, line in
            let ingredient = RecipeIngredient(line: line, position: position)
            ingredient.foodJSON = matches[Validation.comparisonKey(line.name)]
            return ingredient
        }
        for ingredient in new {
            context.insert(ingredient)
        }
        recipe.ingredients = new
    }

    private func ensureExists(_ recipe: Recipe) throws {
        guard recipe.modelContext != nil, !recipe.isDeleted, try self.recipe(id: recipe.id) != nil else {
            throw NutriFitError.notFound(item: "recipe")
        }
    }
}

extension Sequence where Element == Recipe {
    /// Recipes matching `filter`, sorted by title (see `RecipeFilter`).
    public func matching(_ filter: RecipeFilter) -> [Recipe] {
        var byID: [UUID: Recipe] = [:]
        for recipe in self {
            byID[recipe.id] = recipe
        }
        return filter.apply(to: byID.values.map(\.facts)).compactMap { byID[$0.id] }
    }
}
#endif
