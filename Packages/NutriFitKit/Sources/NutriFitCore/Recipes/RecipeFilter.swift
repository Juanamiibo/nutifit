import Foundation

/// What search, filters and duplicate detection need to know about a recipe.
public struct RecipeFacts: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var summary: String
    public var ingredientNames: [String]
    public var category: RecipeCategory
    public var mealType: MealType?
    public var isFavorite: Bool
    public var servings: Int
    public var prepMinutes: Int?
    public var prepMethod: PrepMethod?
    public var nutrition: RecipeNutrition?

    public init(
        id: UUID,
        title: String,
        summary: String = "",
        ingredientNames: [String] = [],
        category: RecipeCategory = .meals,
        mealType: MealType? = nil,
        isFavorite: Bool = false,
        servings: Int = 1,
        prepMinutes: Int? = nil,
        prepMethod: PrepMethod? = nil,
        nutrition: RecipeNutrition? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.ingredientNames = ingredientNames
        self.category = category
        self.mealType = mealType
        self.isFavorite = isFavorite
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.prepMethod = prepMethod
        self.nutrition = nutrition
    }

    public init(id: UUID, draft: RecipeDraft) {
        self.init(
            id: id,
            title: draft.title,
            summary: draft.summary,
            ingredientNames: draft.ingredients.map(\.name),
            category: draft.category,
            mealType: draft.mealType,
            isFavorite: draft.isFavorite,
            servings: draft.servings,
            prepMinutes: draft.prepMinutes,
            prepMethod: draft.prepMethod,
            nutrition: draft.nutrition
        )
    }

    /// Nil when nutrition has not been entered.
    public var nutritionPerServing: Nutrients? {
        nutrition?.perServing(servings: servings)
    }
}

/// Search text, scope and combinable filters for the recipe library.
///
/// Nutrition filters compare values **per serving**. A recipe without nutrition
/// (or without preparation time) is excluded while a filter on that value is
/// active: it cannot be shown as meeting a limit it has no data for.
public struct RecipeFilter: Hashable, Sendable {
    public var searchText: String = ""
    public var scope: RecipeScope = .all
    public var mealType: MealType?
    public var prepMethod: PrepMethod?
    public var maxCaloriesPerServing: Double?
    public var minProteinPerServing: Double?
    public var maxCarbohydratesPerServing: Double?
    public var maxFatPerServing: Double?
    public var maxPrepMinutes: Int?

    public init() {}

    /// Number of active filters (search and scope are not counted).
    public var activeFilterCount: Int {
        [
            mealType != nil,
            prepMethod != nil,
            maxCaloriesPerServing != nil,
            minProteinPerServing != nil,
            maxCarbohydratesPerServing != nil,
            maxFatPerServing != nil,
            maxPrepMinutes != nil
        ].filter { $0 }.count
    }

    /// Removes the filters, keeping search text and scope.
    public mutating func clearFilters() {
        mealType = nil
        prepMethod = nil
        maxCaloriesPerServing = nil
        minProteinPerServing = nil
        maxCarbohydratesPerServing = nil
        maxFatPerServing = nil
        maxPrepMinutes = nil
    }

    public func matches(_ recipe: RecipeFacts) -> Bool {
        switch scope {
        case .all: break
        case .favorites: guard recipe.isFavorite else { return false }
        case .category(let category): guard recipe.category == category else { return false }
        }

        if let mealType, recipe.mealType != mealType {
            return false
        }
        if let prepMethod, recipe.prepMethod != prepMethod {
            return false
        }
        if let maxPrepMinutes {
            guard let minutes = recipe.prepMinutes, minutes <= maxPrepMinutes else { return false }
        }

        let nutritionLimits = [maxCaloriesPerServing, minProteinPerServing, maxCarbohydratesPerServing, maxFatPerServing]
        if nutritionLimits.contains(where: { $0 != nil }) {
            guard let perServing = recipe.nutritionPerServing else { return false }
            if let limit = maxCaloriesPerServing, perServing.energyKcal > limit { return false }
            if let limit = minProteinPerServing, perServing.protein < limit { return false }
            if let limit = maxCarbohydratesPerServing, perServing.carbohydrates > limit { return false }
            if let limit = maxFatPerServing, perServing.fat > limit { return false }
        }

        let words = Validation.comparisonKey(searchText).split(separator: " ")
        if !words.isEmpty {
            let haystack = Validation.comparisonKey(
                ([recipe.title, recipe.summary] + recipe.ingredientNames).joined(separator: " ")
            )
            guard words.allSatisfy({ haystack.contains($0) }) else { return false }
        }
        return true
    }

    /// Matching recipes, sorted by title.
    public func apply(to recipes: [RecipeFacts]) -> [RecipeFacts] {
        recipes.filter(matches).sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
}
