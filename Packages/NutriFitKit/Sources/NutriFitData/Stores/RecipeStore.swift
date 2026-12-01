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
        let valid = try draft.validated()
        let recipe = Recipe()
        context.insert(recipe)
        recipe.apply(valid)
        replaceIngredients(of: recipe, with: valid.ingredients)
        try context.saveOrRollback("save the recipe")
        return recipe
    }

    public func update(_ recipe: Recipe, with draft: RecipeDraft) throws {
        try ensureExists(recipe)
        let valid = try draft.validated()
        recipe.apply(valid)
        replaceIngredients(of: recipe, with: valid.ingredients)
        recipe.updatedAt = Date()
        try context.saveOrRollback("save the recipe")
    }

    public func setFavorite(_ recipe: Recipe, _ isFavorite: Bool) throws {
        try ensureExists(recipe)
        recipe.isFavorite = isFavorite
        recipe.updatedAt = Date()
        try context.saveOrRollback("update the favorite")
    }

    /// Deletes the recipe and its ingredients. Diary entries keep their own copy of
    /// the nutrients, so past days are not affected.
    public func delete(_ recipe: Recipe) throws {
        try ensureExists(recipe)
        context.delete(recipe)
        try context.saveOrRollback("delete the recipe")
    }

    private func replaceIngredients(of recipe: Recipe, with lines: [IngredientLine]) {
        for old in recipe.ingredients ?? [] {
            context.delete(old)
        }
        let new = lines.enumerated().map { RecipeIngredient(line: $1, position: $0) }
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
