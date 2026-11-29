import Foundation

/// The values of a recipe that filters and list rows need, independent of persistence.
public struct RecipeSummary: Hashable, Sendable {
    public var perServing: Macros?
    public var prepMinutes: Int?
    public var categories: Set<RecipeCategory>
    public var mealTypes: Set<MealType>

    public init(perServing: Macros?, prepMinutes: Int?, categories: Set<RecipeCategory>, mealTypes: Set<MealType>) {
        self.perServing = perServing
        self.prepMinutes = prepMinutes
        self.categories = categories
        self.mealTypes = mealTypes
    }
}

/// A closed range filter where either bound may be open.
public struct ValueRange: Hashable, Sendable {
    public var minimum: Double?
    public var maximum: Double?

    public init(minimum: Double? = nil, maximum: Double? = nil) {
        self.minimum = minimum
        self.maximum = maximum
    }

    public var isActive: Bool { minimum != nil || maximum != nil }

    /// `nil` values never match an active range: a recipe without nutrition data
    /// can't be shown as "under 500 kcal".
    public func contains(_ value: Double?) -> Bool {
        guard isActive else { return true }
        guard let value else { return false }
        if let minimum, value < minimum { return false }
        if let maximum, value > maximum { return false }
        return true
    }
}

/// Combinable recipe filters (all active criteria must match).
public struct RecipeFilter: Hashable, Sendable {
    /// Per serving.
    public var calories = ValueRange()
    public var protein = ValueRange()
    public var carbohydrates = ValueRange()
    public var fat = ValueRange()
    public var maxPrepMinutes: Int?
    /// Recipe must be suitable for at least one of these meal types.
    public var mealTypes: Set<MealType> = []

    public init() {}

    public var activeCount: Int {
        [calories.isActive, protein.isActive, carbohydrates.isActive, fat.isActive, maxPrepMinutes != nil, !mealTypes.isEmpty]
            .filter { $0 }.count
    }

    public var isActive: Bool { activeCount > 0 }

    public func matches(_ recipe: RecipeSummary) -> Bool {
        guard calories.contains(recipe.perServing?.energyKcal),
              protein.contains(recipe.perServing?.protein),
              carbohydrates.contains(recipe.perServing?.carbohydrates),
              fat.contains(recipe.perServing?.fat) else { return false }
        if let maxPrepMinutes {
            guard let prep = recipe.prepMinutes, prep <= maxPrepMinutes else { return false }
        }
        if !mealTypes.isEmpty, recipe.mealTypes.isDisjoint(with: mealTypes) { return false }
        return true
    }
}

/// Detects disliked foods in a recipe's ingredients (per-profile preference).
public enum PreferenceMatcher {
    /// Disliked items (as typed by the user) that appear in any ingredient name.
    public static func dislikedFoods(_ disliked: [String], in ingredientNames: [String]) -> [String] {
        let ingredientTokenSets = ingredientNames.map { Set(TextNormalizer.tokens($0)) }
        return disliked.filter { item in
            let tokens = Set(TextNormalizer.tokens(item))
            guard !tokens.isEmpty else { return false }
            return ingredientTokenSets.contains { tokens.isSubset(of: $0) }
        }
    }
}

/// Deterministic preparation of imported drafts before the review screen.
public enum DraftPreparation {

    /// Links ingredients whose name matches exactly one catalog food (shown to the
    /// user as a suggestion they can change). Ambiguous names (raw vs cooked,
    /// several cuts) are left unlinked so the user chooses.
    ///
    /// An unquantified line ("salt to taste") whose matched food has zero energy and
    /// macros is excluded from the calculation, since any amount contributes nothing.
    public static func linkUnambiguousFoods(_ content: inout RecipeContent, catalog: FoodCatalog) {
        for index in content.ingredients.indices where content.ingredients[index].food == nil && content.ingredients[index].manualMacros == nil {
            guard case .unique(let food) = catalog.resolve(content.ingredients[index].name) else { continue }
            content.ingredients[index].food = food
            if content.ingredients[index].quantity == nil, food.per100.isZero {
                content.ingredients[index].isExcluded = true
                let note = content.ingredients[index].note.map { $0 + " · " } ?? ""
                content.ingredients[index].note = note + "No energy or macros"
            }
        }
    }
}
