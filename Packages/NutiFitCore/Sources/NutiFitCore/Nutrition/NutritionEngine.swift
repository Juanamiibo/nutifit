import Foundation

/// Why an item could not be (fully) calculated.
public enum NutritionIssue: Error, Hashable, Sendable {
    /// No food is linked and no manual values were entered.
    case noNutritionData
    /// The amount is unknown ("to taste", a range, not stated).
    case missingQuantity
    case invalidQuantity
    /// The unit text was not recognised.
    case unrecognizedUnit(String?)
    /// Volume ↔ mass conversion needs a density this food does not have.
    case needsDensity
    /// A count unit (piece, slice, clove, pinch) needs a typical weight this food does not have.
    case needsPortionWeight(MeasurementUnit)
    /// "Servings" was used but the food has no declared serving size.
    case needsServingSize
    /// A recipe logged by weight needs the weight of the finished dish.
    case needsTotalWeight
    /// The recipe has no ingredients and no manual values.
    case noIngredients

    public var message: String {
        switch self {
        case .noNutritionData:
            return "No nutrition data. Choose a food or enter values manually."
        case .missingQuantity:
            return "Amount missing."
        case .invalidQuantity:
            return "Amount must be greater than zero."
        case .unrecognizedUnit(let text):
            if let text, !text.isEmpty { return "Unit “\(text)” not recognised." }
            return "Unit missing."
        case .needsDensity:
            return "This food has no density data, so volume and weight can’t be converted. Enter the amount in the food’s own unit or add a density."
        case .needsPortionWeight(let unit):
            return "Typical weight of one \(unit.symbol) is unknown. Enter the amount in grams instead."
        case .needsServingSize:
            return "This food has no serving size. Enter the amount in grams or millilitres."
        case .needsTotalWeight:
            return "Weigh the finished dish and enter its total weight to log by grams."
        case .noIngredients:
            return "No ingredients yet."
        }
    }
}

/// The result of evaluating one recipe ingredient (or one diary food).
public struct IngredientEvaluation: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// `nil` when the item could not be calculated (`status == .partial`).
    public var macros: Macros?
    public var status: NutritionStatus
    public var issue: NutritionIssue?
    /// Amount converted to the food's basis unit (g or ml), when applicable.
    public var basisAmount: Double?
    public var source: NutritionSource?
    public var isExcluded: Bool
    /// Human-readable explanation of an approximate conversion, if one was used.
    public var approximation: String?

    public var needsReview: Bool { status == .partial }
}

/// The nutrition of a whole recipe.
public struct RecipeNutrition: Hashable, Sendable {
    /// Sum over all ingredients that could be calculated. For `.partial` this is a lower bound.
    public var total: Macros
    /// `total / servings`, or the manual values in manual mode. `nil` if servings are unknown.
    public var perServing: Macros?
    public var servings: Double?
    public var status: NutritionStatus
    public var evaluations: [IngredientEvaluation]
    /// True when the values shown are the user's manual values.
    public var isManual: Bool
    /// Recipe-level problems (e.g. no ingredients).
    public var recipeIssues: [NutritionIssue]

    /// Ingredients that need the user's attention, in recipe order.
    public var ingredientsNeedingReview: [IngredientEvaluation] {
        evaluations.filter(\.needsReview)
    }

    public var estimatedIngredients: [IngredientEvaluation] {
        evaluations.filter { $0.status == .estimated }
    }
}

/// Deterministic nutrition calculations.
///
/// Rules (see docs/ARCHITECTURE.md, "Nutrition engine"):
/// * Food values are per 100 g or per 100 ml. `value = per100 × amount / 100`.
/// * Mass ↔ mass and volume ↔ volume conversions use exact factors.
/// * Volume ↔ mass is only allowed with a density from the food data or a household
///   measure defined for that food. Such conversions are marked `.estimated`.
/// * Count units (pieces, slices…) need a food-specific typical weight → `.estimated`.
/// * Nothing is ever guessed: missing data makes the item `.partial` with an issue.
public enum NutritionEngine {

    // MARK: Amount conversion

    /// Converts `quantity unit` into the food's basis unit (g or ml).
    ///
    /// - Returns: the amount and whether the conversion was exact, or the issue that prevents it.
    public static func basisAmount(
        of food: FoodItem,
        quantity: Double,
        unit: MeasurementUnit
    ) -> Result<(amount: Double, isExact: Bool, note: String?), NutritionIssue> {
        guard quantity.isFinite, quantity > 0 else { return .failure(.invalidQuantity) }

        let basisDimension = food.basis.dimension

        // 1. A portion defined for exactly this unit wins (e.g. "1 cup flour ≈ 125 g").
        //    Portions are typical weights, therefore approximate.
        if unit.dimension != basisDimension || unit == .cup || unit.dimension == .count,
           let portion = food.portion(for: unit) {
            return .success((quantity * portion.amount, false, "1 \(unit.symbol) ≈ \(NumberFormatting.quantity(portion.amount)) \(food.basis.baseUnit.symbol) (\(portion.label))"))
        }

        switch unit.dimension {
        case .count:
            if unit == .serving {
                guard let serving = food.servingSize, serving > 0 else { return .failure(.needsServingSize) }
                // A declared serving size (packaging or user) is treated as exact.
                return .success((quantity * serving, true, nil))
            }
            return .failure(.needsPortionWeight(unit))

        case .mass, .volume:
            guard let factor = unit.baseFactor else { return .failure(.unrecognizedUnit(unit.rawValue)) }
            let baseAmount = quantity * factor           // grams or millilitres
            if unit.dimension == basisDimension {
                return .success((baseAmount, unit.isExactConversion, unit.isExactConversion ? nil : "1 cup taken as 240 ml"))
            }
            // Cross-dimension: needs density.
            guard let density = effectiveDensity(of: food), density > 0 else {
                return .failure(.needsDensity)
            }
            let converted: Double
            if unit.dimension == .volume {
                converted = baseAmount * density          // ml → g
            } else {
                converted = baseAmount / density          // g → ml
            }
            return .success((converted, false, "Density \(NumberFormatting.quantity(density)) g/ml"))
        }
    }

    /// Density from the food data, or derived from a household volume measure for that
    /// food (e.g. "1 tbsp honey = 21 g" → 1.4 g/ml).
    public static func effectiveDensity(of food: FoodItem) -> Double? {
        if let density = food.densityGramsPerMl { return density }
        guard food.basis == .per100g else { return nil }
        for portion in food.portions where portion.unit.dimension == .volume {
            if let millilitres = portion.unit.baseFactor, millilitres > 0 {
                return portion.amount / millilitres
            }
        }
        return nil
    }

    /// Nutrition of `quantity unit` of `food`.
    public static func evaluate(food: FoodItem, quantity: Double, unit: MeasurementUnit) -> IngredientEvaluation {
        evaluate(id: UUID(), name: food.displayName, food: food, quantity: quantity, unit: unit)
    }

    private static func evaluate(id: UUID, name: String, food: FoodItem, quantity: Double, unit: MeasurementUnit) -> IngredientEvaluation {
        switch basisAmount(of: food, quantity: quantity, unit: unit) {
        case .success(let converted):
            let macros = food.per100.scaled(by: converted.amount / 100)
            return IngredientEvaluation(
                id: id, name: name, macros: macros,
                status: converted.isExact ? .complete : .estimated,
                issue: nil, basisAmount: converted.amount, source: food.source,
                isExcluded: false, approximation: converted.note
            )
        case .failure(let issue):
            return IngredientEvaluation(
                id: id, name: name, macros: nil, status: .partial, issue: issue,
                basisAmount: nil, source: food.source, isExcluded: false, approximation: nil
            )
        }
    }

    // MARK: Ingredients

    public static func evaluate(_ ingredient: RecipeIngredient) -> IngredientEvaluation {
        let name = ingredient.name.isEmpty ? ingredient.originalText : ingredient.name

        if ingredient.isExcluded {
            return IngredientEvaluation(
                id: ingredient.id, name: name, macros: .zero, status: .complete, issue: nil,
                basisAmount: nil, source: nil, isExcluded: true, approximation: nil
            )
        }
        // Manual values for the whole line take precedence over a linked food:
        // the user typed them explicitly.
        if let manual = ingredient.manualMacros {
            return IngredientEvaluation(
                id: ingredient.id, name: name, macros: manual, status: .complete, issue: nil,
                basisAmount: nil, source: .userEntered, isExcluded: false, approximation: nil
            )
        }
        guard let food = ingredient.food else {
            return IngredientEvaluation(
                id: ingredient.id, name: name, macros: nil, status: .partial, issue: .noNutritionData,
                basisAmount: nil, source: nil, isExcluded: false, approximation: nil
            )
        }
        guard let quantity = ingredient.quantity else {
            return IngredientEvaluation(
                id: ingredient.id, name: name, macros: nil, status: .partial, issue: .missingQuantity,
                basisAmount: nil, source: food.source, isExcluded: false, approximation: nil
            )
        }
        guard let unit = ingredient.unit else {
            return IngredientEvaluation(
                id: ingredient.id, name: name, macros: nil, status: .partial,
                issue: .unrecognizedUnit(ingredient.unrecognizedUnit),
                basisAmount: nil, source: food.source, isExcluded: false, approximation: nil
            )
        }
        return evaluate(id: ingredient.id, name: name, food: food, quantity: quantity, unit: unit)
    }

    // MARK: Recipes

    /// Nutrition as calculated from the ingredients, ignoring any manual values.
    public static func calculate(_ recipe: RecipeContent) -> RecipeNutrition {
        let evaluations = recipe.ingredients.map(evaluate)
        let total = Macros.sum(evaluations.compactMap(\.macros))
        var status = NutritionStatus.combined(evaluations.map(\.status))
        var recipeIssues: [NutritionIssue] = []
        if recipe.ingredients.isEmpty {
            status = .partial
            recipeIssues.append(.noIngredients)
        }
        let servings = validServings(recipe.servings)
        return RecipeNutrition(
            total: total,
            perServing: servings.map { total.scaled(by: 1 / $0) },
            servings: servings,
            status: status,
            evaluations: evaluations,
            isManual: false,
            recipeIssues: recipeIssues
        )
    }

    /// Nutrition to display: manual values when the recipe is in manual mode,
    /// otherwise the calculation.
    public static func effective(_ recipe: RecipeContent) -> RecipeNutrition {
        var result = calculate(recipe)
        if case .manual(let perServing, _) = recipe.nutritionMode {
            result.perServing = perServing
            result.total = perServing.scaled(by: result.servings ?? 1)
            // The user vouches for manual values. Ingredient gaps no longer affect the figure.
            result.status = .complete
            result.isManual = true
            result.recipeIssues = []
        }
        return result
    }

    private static func validServings(_ servings: Double?) -> Double? {
        guard let servings, servings.isFinite, servings > 0 else { return nil }
        return servings
    }

    // MARK: Diary portions of recipes

    /// Nutrition of a portion of a recipe, given per-serving values.
    public static func recipePortion(
        perServing: Macros?,
        total: Macros?,
        totalWeightGrams: Double?,
        status: NutritionStatus,
        quantity: Double,
        unit: MeasurementUnit
    ) -> (macros: Macros?, status: NutritionStatus, issue: NutritionIssue?) {
        guard quantity.isFinite, quantity > 0 else { return (nil, .partial, .invalidQuantity) }
        switch unit {
        case .serving:
            guard let perServing else { return (nil, .partial, .noNutritionData) }
            return (perServing.scaled(by: quantity), status, nil)
        case .gram, .kilogram, .milligram, .ounce, .pound:
            guard let total else { return (nil, .partial, .noNutritionData) }
            guard let weight = totalWeightGrams, weight > 0 else { return (nil, .partial, .needsTotalWeight) }
            let grams = quantity * (unit.baseFactor ?? 1)
            return (total.scaled(by: grams / weight), status, nil)
        default:
            return (nil, .partial, .unrecognizedUnit(unit.rawValue))
        }
    }
}
