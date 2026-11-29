import Foundation

/// A snapshot of a recipe's per-serving nutrition, stored inside diary entries and
/// custom meals so history never changes when the recipe is edited later.
public struct RecipeSnapshot: Codable, Hashable, Sendable {
    public var recipeID: UUID
    public var title: String
    public var perServing: Macros?
    public var total: Macros?
    public var totalWeightGrams: Double?
    public var status: NutritionStatus

    public init(recipeID: UUID, title: String, perServing: Macros?, total: Macros?, totalWeightGrams: Double?, status: NutritionStatus) {
        self.recipeID = recipeID
        self.title = title
        self.perServing = perServing
        self.total = total
        self.totalWeightGrams = totalWeightGrams
        self.status = status
    }

    public init(recipeID: UUID, content: RecipeContent) {
        let nutrition = NutritionEngine.effective(content)
        self.init(
            recipeID: recipeID,
            title: content.title,
            perServing: nutrition.perServing,
            total: nutrition.servings == nil ? nil : nutrition.total,
            totalWeightGrams: content.totalWeightGrams,
            status: nutrition.status
        )
    }
}

/// What a diary entry or a custom meal component refers to.
public enum LoggedItem: Codable, Hashable, Sendable {
    /// A single food (catalog, Open Food Facts or custom) with an amount.
    case food(FoodItem)
    /// A saved recipe, measured in servings (or grams when the dish weight is known).
    case recipe(RecipeSnapshot)
    /// A saved custom meal, measured in multiples of the whole meal.
    case customMeal(id: UUID, name: String, components: [MealComponent])
    /// Values typed directly by the user ("Quick add"). Quantity is informational.
    case quickAdd(Macros)

    public var displayName: String {
        switch self {
        case .food(let food): return food.displayName
        case .recipe(let snapshot): return snapshot.title
        case .customMeal(_, let name, _): return name
        case .quickAdd: return "Quick add"
        }
    }
}

/// One element of a custom meal: an item plus the amount used.
public struct MealComponent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var item: LoggedItem
    public var quantity: Double
    public var unit: MeasurementUnit

    public init(id: UUID = UUID(), item: LoggedItem, quantity: Double, unit: MeasurementUnit) {
        self.id = id
        self.item = item
        self.quantity = quantity
        self.unit = unit
    }
}

public struct PortionNutrition: Hashable, Sendable {
    public var macros: Macros?
    public var status: NutritionStatus
    public var issue: NutritionIssue?
    /// For custom meals: names of components that could not be calculated.
    public var incompleteComponents: [String]

    public init(macros: Macros?, status: NutritionStatus, issue: NutritionIssue?, incompleteComponents: [String] = []) {
        self.macros = macros
        self.status = status
        self.issue = issue
        self.incompleteComponents = incompleteComponents
    }
}

extension NutritionEngine {

    /// Nutrition for `quantity unit` of any loggable item.
    public static func portion(of item: LoggedItem, quantity: Double, unit: MeasurementUnit) -> PortionNutrition {
        guard quantity.isFinite, quantity > 0 else {
            return PortionNutrition(macros: nil, status: .partial, issue: .invalidQuantity)
        }
        switch item {
        case .food(let food):
            let evaluation = evaluate(food: food, quantity: quantity, unit: unit)
            return PortionNutrition(macros: evaluation.macros, status: evaluation.status, issue: evaluation.issue)

        case .recipe(let snapshot):
            let result = recipePortion(
                perServing: snapshot.perServing,
                total: snapshot.total,
                totalWeightGrams: snapshot.totalWeightGrams,
                status: snapshot.status,
                quantity: quantity,
                unit: unit
            )
            return PortionNutrition(macros: result.macros, status: result.status, issue: result.issue)

        case .customMeal(_, _, let components):
            guard unit == .serving else {
                return PortionNutrition(macros: nil, status: .partial, issue: .unrecognizedUnit(unit.rawValue))
            }
            let whole = mealTotal(components)
            return PortionNutrition(
                macros: whole.macros?.scaled(by: quantity),
                status: whole.status,
                issue: whole.issue,
                incompleteComponents: whole.incompleteComponents
            )

        case .quickAdd(let macros):
            // Quick-add values are the values for the amount the user ate.
            return PortionNutrition(macros: unit == .serving ? macros.scaled(by: quantity) : macros, status: .complete, issue: nil)
        }
    }

    /// Total nutrition of a custom meal (one "serving" = the whole combination).
    public static func mealTotal(_ components: [MealComponent]) -> PortionNutrition {
        guard !components.isEmpty else {
            return PortionNutrition(macros: nil, status: .partial, issue: .noIngredients)
        }
        var total = Macros.zero
        var statuses: [NutritionStatus] = []
        var incomplete: [String] = []
        for component in components {
            let result = portion(of: component.item, quantity: component.quantity, unit: component.unit)
            if let macros = result.macros { total += macros }
            if result.macros == nil { incomplete.append(component.item.displayName) }
            statuses.append(result.macros == nil ? .partial : result.status)
        }
        return PortionNutrition(
            macros: total,
            status: NutritionStatus.combined(statuses),
            issue: nil,
            incompleteComponents: incomplete
        )
    }
}
