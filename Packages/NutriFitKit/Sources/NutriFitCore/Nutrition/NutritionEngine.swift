import Foundation

/// What a written unit measures.
public enum MeasureKind: Equatable, Sendable {
    case mass(gramsPerUnit: Double)
    case volume(millilitersPerUnit: Double)
    /// A count: "2 eggs", "1 clove garlic", "3 pieces".
    case piece
    case slice
    /// Units too vague to convert ("pinch", "can", "serving").
    case unsupported(String)

    /// Metric definitions: 1 tsp = 5 ml, 1 tbsp = 15 ml, 1 cup = 250 ml (metric cup).
    public static func of(_ unit: String?) -> MeasureKind {
        switch unit {
        case nil, "piece", "clove": .piece
        case "slice": .slice
        case "g": .mass(gramsPerUnit: 1)
        case "kg": .mass(gramsPerUnit: 1000)
        case "mg": .mass(gramsPerUnit: 0.001)
        case "ml": .volume(millilitersPerUnit: 1)
        case "cl": .volume(millilitersPerUnit: 10)
        case "dl": .volume(millilitersPerUnit: 100)
        case "l": .volume(millilitersPerUnit: 1000)
        case "tsp": .volume(millilitersPerUnit: 5)
        case "tbsp": .volume(millilitersPerUnit: 15)
        case "cup": .volume(millilitersPerUnit: 250)
        case let other?: .unsupported(other)
        }
    }
}

/// Why an ingredient has no calculated nutrition yet.
public enum PendingReason: Error, Hashable, Sendable {
    case notMatched
    case noQuantity
    case needsDensity
    case needsPieceWeight
    case needsSliceWeight
    case unsupportedUnit(String)

    public var message: String {
        switch self {
        case .notMatched: "Not matched to a food"
        case .noQuantity: "No quantity"
        case .needsDensity: "Weight of this volume unknown — use grams"
        case .needsPieceWeight: "Weight of one piece unknown"
        case .needsSliceWeight: "Weight of one slice unknown"
        case .unsupportedUnit(let unit): "“\(unit)” cannot be converted — use grams or ml"
        }
    }
}

/// Nutrition of one ingredient.
public enum IngredientNutrition: Hashable, Sendable {
    /// `estimated` is true when a conversion relied on an average (density of a
    /// spoon or cup, weight of a piece or slice).
    case calculated(Nutrients, estimated: Bool)
    case pending(PendingReason)

    public var nutrients: Nutrients? {
        if case .calculated(let nutrients, _) = self { return nutrients }
        return nil
    }
}

/// Integrity of a recipe's calculated nutrition.
public enum CalculationStatus: String, Codable, Sendable {
    /// Every ingredient has exact data.
    case complete
    /// Every ingredient has data, but some conversions use averages.
    case estimated
    /// Some ingredients are pending: the totals are a lower bound.
    case partial

    public var displayName: String {
        switch self {
        case .complete: "Complete"
        case .estimated: "Estimated"
        case .partial: "Partial"
        }
    }

    public var explanation: String {
        switch self {
        case .complete: "All ingredients have nutrition data."
        case .estimated: "All ingredients have data; some amounts were converted using average weights or densities."
        case .partial: "Some ingredients are missing data, so the real values are higher than shown."
        }
    }
}

/// Result of calculating a recipe from its ingredients.
public struct RecipeCalculation: Hashable, Sendable {
    public var results: [IngredientNutrition]
    /// Sum of the calculated ingredients only (pending ones contribute nothing).
    public var total: Nutrients
    public var status: CalculationStatus

    public var pendingCount: Int {
        results.filter { if case .pending = $0 { true } else { false } }.count
    }

    public func perServing(servings: Int) -> Nutrients {
        total.scaled(by: 1 / Double(max(servings, 1)))
    }
}

/// Calculates nutrition from ingredients and foods. Pure functions, full precision.
public enum NutritionEngine {
    /// Amount of the ingredient expressed in the food's basis unit (grams for
    /// per-100 g foods, millilitres for per-100 ml foods).
    public static func amountInBasisUnit(
        quantity: Double?,
        unit: String?,
        food: Food
    ) -> Result<(amount: Double, estimated: Bool), PendingReason> {
        guard let quantity, quantity.isFinite, quantity > 0 else {
            return .failure(.noQuantity)
        }

        // First convert to grams or millilitres, whichever the unit naturally gives.
        var grams: Double?
        var milliliters: Double?
        var estimated = false
        switch MeasureKind.of(unit) {
        case .mass(let factor):
            grams = quantity * factor
        case .volume(let factor):
            milliliters = quantity * factor
            // Kitchen measures (tsp, tbsp, cup) are nominal volumes.
            estimated = ["tsp", "tbsp", "cup"].contains(unit ?? "")
        case .piece:
            guard let pieceGrams = food.pieceGrams else { return .failure(.needsPieceWeight) }
            grams = quantity * pieceGrams
            estimated = true
        case .slice:
            guard let sliceGrams = food.sliceGrams else { return .failure(.needsSliceWeight) }
            grams = quantity * sliceGrams
            estimated = true
        case .unsupported(let name):
            return .failure(.unsupportedUnit(name))
        }

        switch food.basis {
        case .per100g:
            if let grams {
                return .success((grams, estimated))
            }
            guard let milliliters, let density = food.densityGramsPerMl else { return .failure(.needsDensity) }
            return .success((milliliters * density, true))
        case .per100ml:
            if let milliliters {
                return .success((milliliters, estimated))
            }
            guard let grams, let density = food.densityGramsPerMl, density > 0 else { return .failure(.needsDensity) }
            return .success((grams / density, true))
        }
    }

    public static func nutrition(of line: IngredientLine, food: Food?) -> IngredientNutrition {
        guard let food else {
            return .pending(.notMatched)
        }
        switch amountInBasisUnit(quantity: line.quantity, unit: line.unit, food: food) {
        case .success(let result):
            return .calculated(food.per100.scaled(by: result.amount / 100), estimated: result.estimated)
        case .failure(let reason):
            return .pending(reason)
        }
    }

    /// Nil when there are no ingredients.
    public static func calculate(_ ingredients: [(line: IngredientLine, food: Food?)]) -> RecipeCalculation? {
        guard !ingredients.isEmpty else {
            return nil
        }
        let results = ingredients.map { nutrition(of: $0.line, food: $0.food) }
        let total = results.compactMap(\.nutrients).total()
        let status: CalculationStatus
        if results.contains(where: { if case .pending = $0 { true } else { false } }) {
            status = .partial
        } else if results.contains(where: { if case .calculated(_, true) = $0 { true } else { false } }) {
            status = .estimated
        } else {
            status = .complete
        }
        return RecipeCalculation(results: results, total: total, status: status)
    }
}
