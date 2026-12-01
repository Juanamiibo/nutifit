#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Basic create/read/update/delete for the shared recipe library.
///
/// Phase 1 scope: proves the library store works. Phase 2 extends it with the full
/// recipe content, search, filters, favourites and duplicate detection.
@MainActor
public struct RecipeStore {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// All recipes, alphabetically.
    public func allRecipes() throws -> [Recipe] {
        let recipes = try context.fetchOrThrow(FetchDescriptor<Recipe>(), "load the recipes")
        return recipes.sorted {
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

    @discardableResult
    public func create(title: String, notes: String = "") throws -> Recipe {
        let recipe = Recipe(title: try RecipeRules.validatedTitle(title), notes: notes)
        context.insert(recipe)
        try context.saveOrRollback("save the recipe")
        return recipe
    }

    public func update(_ recipe: Recipe, title: String, notes: String) throws {
        try ensureExists(recipe)
        recipe.title = try RecipeRules.validatedTitle(title)
        recipe.notes = notes
        recipe.updatedAt = Date()
        try context.saveOrRollback("save the recipe")
    }

    public func delete(_ recipe: Recipe) throws {
        try ensureExists(recipe)
        context.delete(recipe)
        try context.saveOrRollback("delete the recipe")
    }

    private func ensureExists(_ recipe: Recipe) throws {
        guard recipe.modelContext != nil, !recipe.isDeleted, try self.recipe(id: recipe.id) != nil else {
            throw NutriFitError.notFound(item: "recipe")
        }
    }
}
#endif
