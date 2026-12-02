import Foundation

/// The editable content of a recipe, independent of the database.
///
/// The recipe editor (and, in Phase 7, every importer) produces a draft; the store
/// validates it and writes it. Manually created and imported recipes therefore
/// share exactly the same structure.
public struct RecipeDraft: Hashable, Sendable {
    public var title: String
    public var summary: String
    public var category: RecipeCategory
    public var mealType: MealType?
    public var servings: Int
    public var prepMinutes: Int?
    public var prepMethod: PrepMethod?
    public var ingredients: [IngredientLine]
    public var instructions: String
    public var nutrition: RecipeNutrition?
    public var source: String
    public var notes: String
    public var isFavorite: Bool
    public var imageData: Data?

    public static let servingsRange = 1...100
    public static let prepMinutesRange = 0...1440

    public init(
        title: String = "",
        summary: String = "",
        category: RecipeCategory = .meals,
        mealType: MealType? = nil,
        servings: Int = 1,
        prepMinutes: Int? = nil,
        prepMethod: PrepMethod? = nil,
        ingredients: [IngredientLine] = [],
        instructions: String = "",
        nutrition: RecipeNutrition? = nil,
        source: String = "",
        notes: String = "",
        isFavorite: Bool = false,
        imageData: Data? = nil
    ) {
        self.title = title
        self.summary = summary
        self.category = category
        self.mealType = mealType
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.prepMethod = prepMethod
        self.ingredients = ingredients
        self.instructions = instructions
        self.nutrition = nutrition
        self.source = source
        self.notes = notes
        self.isFavorite = isFavorite
        self.imageData = imageData
    }

    /// A trimmed copy, or an error describing the first invalid field.
    public func validated() throws -> RecipeDraft {
        var draft = self
        draft.title = try RecipeRules.validatedTitle(title)
        draft.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.instructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.ingredients = ingredients.compactMap { line in
            let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : IngredientLine(quantity: line.quantity, unit: line.unit, name: name)
        }

        guard Self.servingsRange.contains(servings) else {
            throw NutriFitError.invalidInput(field: "Servings", reason: "Use a number from 1 to 100.")
        }
        if let prepMinutes, !Self.prepMinutesRange.contains(prepMinutes) {
            throw NutriFitError.invalidInput(field: "Preparation time", reason: "Use a number of minutes from 0 to 1440.")
        }
        if let quantity = draft.ingredients.compactMap(\.quantity).first(where: { !$0.isFinite || $0 <= 0 }) {
            throw NutriFitError.invalidInput(field: "Ingredients", reason: "Quantity \(quantity) is not valid.")
        }
        if let nutrition {
            _ = try Validation.validatedNutrients(nutrition.values)
        }
        return draft
    }
}
