#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Reads and writes the meal plan and the ticked shopping items of **one** profile
/// (same scoping rules as `DiaryStore`).
@MainActor
public struct PlanStore {
    public let profileID: UUID
    private let context: ModelContext

    public init(context: ModelContext, profileID: UUID) {
        self.context = context
        self.profileID = profileID
    }

    // MARK: Plan

    /// Planned meals of a week: by day, then in meal order.
    public func meals(in week: PlanWeek) throws -> [PlannedMeal] {
        let owner = profileID
        let first = week.start.rawValue
        let last = week.end.rawValue
        let descriptor = FetchDescriptor<PlannedMeal>(
            predicate: #Predicate<PlannedMeal> { $0.profileID == owner && $0.dayValue >= first && $0.dayValue <= last }
        )
        return try context.fetchOrThrow(descriptor, "load the plan").inPlanOrder()
    }

    @discardableResult
    public func add(_ recipe: Recipe, servings: Int, mealType: MealType, on day: DayKey) throws -> PlannedMeal {
        let meal = PlannedMeal(
            profileID: profileID, day: day, mealType: mealType,
            recipeID: recipe.id, recipeTitle: recipe.title, servings: try PlanRules.validatedServings(servings)
        )
        context.insert(meal)
        try context.saveOrRollback("save the plan")
        return meal
    }

    public func update(_ meal: PlannedMeal, servings: Int, mealType: MealType, day: DayKey) throws {
        try ensureOwned(meal)
        meal.servings = try PlanRules.validatedServings(servings)
        meal.mealTypeRaw = mealType.rawValue
        meal.dayValue = day.rawValue
        try context.saveOrRollback("save the plan")
    }

    public func delete(_ meal: PlannedMeal) throws {
        try ensureOwned(meal)
        context.delete(meal)
        try context.saveOrRollback("change the plan")
    }

    // MARK: Shopping list

    public func checks(in week: PlanWeek) throws -> [ShoppingCheck] {
        let owner = profileID
        let value = week.start.rawValue
        return try context.fetchOrThrow(
            FetchDescriptor<ShoppingCheck>(predicate: #Predicate<ShoppingCheck> { $0.profileID == owner && $0.weekValue == value }),
            "load the shopping list"
        )
    }

    /// Ticks an item as bought, or unticks it.
    public func setChecked(_ item: ShoppingItem, _ isChecked: Bool, in week: PlanWeek) throws {
        for check in try checks(in: week) where check.itemKey == item.key {
            context.delete(check)
        }
        if isChecked {
            context.insert(ShoppingCheck(profileID: profileID, week: week, item: item))
        }
        try context.saveOrRollback("update the shopping list")
    }

    private func ensureOwned(_ meal: PlannedMeal) throws {
        guard meal.modelContext != nil, !meal.isDeleted, meal.profileID == profileID else {
            throw NutriFitError.notFound(item: "planned meal")
        }
    }
}

extension Sequence where Element == PlannedMeal {
    /// By day, then breakfast to dinner, then in the order they were added.
    public func inPlanOrder() -> [PlannedMeal] {
        sorted {
            ($0.dayValue, $0.mealType.dayOrder, $0.createdAt) < ($1.dayValue, $1.mealType.dayOrder, $1.createdAt)
        }
    }

    /// The shopping list of these meals with the current recipes, and the titles of
    /// the meals it cannot cover (recipe deleted, or without ingredients).
    public func shoppingList(recipes: [Recipe]) -> (list: ShoppingList, notIncluded: [String]) {
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var planned: [PlannedRecipe] = []
        var notIncluded: [String] = []
        for meal in inPlanOrder() where meal.servings > 0 {
            let lines = byID[meal.recipeID]?.ingredientLines ?? []
            if let recipe = byID[meal.recipeID], !lines.isEmpty {
                planned.append(PlannedRecipe(
                    title: recipe.title, plannedServings: meal.servings, recipeServings: recipe.servings, ingredients: lines
                ))
            } else if !notIncluded.contains(meal.recipeTitle) {
                notIncluded.append(meal.recipeTitle)
            }
        }
        return (ShoppingList(recipes: planned), notIncluded)
    }
}
#endif
