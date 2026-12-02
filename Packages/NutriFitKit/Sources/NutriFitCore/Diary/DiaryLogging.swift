import Foundation

/// What a diary entry was logged from. Stored with the entry so the amount can
/// be changed later and the nutrients recalculated, even offline and even if the
/// recipe or food changes or is deleted afterwards.
public enum DiaryItemSource: Hashable, Sendable, Codable {
    /// A food (catalog, Open Food Facts or manual), with its values per 100 g/ml.
    case food(Food)
    /// A library recipe, with its nutrition per serving at the time of logging.
    /// `status` is the calculation status when the values were calculated, nil if typed.
    case recipe(id: UUID, title: String, perServing: Nutrients, status: CalculationStatus?)
    /// A meal typed by the user: the values of one serving.
    case custom(perServing: Nutrients)
}

/// Units offered when logging, as canonical unit symbols.
public enum DiaryUnit {
    public static let grams = "g"
    public static let milliliters = "ml"
    public static let serving = "serving"
    public static let piece = "piece"
    public static let slice = "slice"

    public static func displayName(_ unit: String, quantity: Double = 2) -> String {
        switch unit {
        case serving: quantity == 1 ? "serving" : "servings"
        case piece: quantity == 1 ? "piece" : "pieces"
        case slice: quantity == 1 ? "slice" : "slices"
        default: unit
        }
    }
}

/// Rules and calculations for logging food in the diary.
public enum DiaryLogging {
    public static let maximumQuantity: Double = 10_000

    /// Units that can be calculated for this source, the usual one first.
    public static func units(for source: DiaryItemSource) -> [String] {
        switch source {
        case .recipe, .custom:
            return [DiaryUnit.serving]
        case .food(let food):
            var units: [String] = []
            switch food.basis {
            case .per100g:
                units.append(DiaryUnit.grams)
                if food.densityGramsPerMl != nil { units.append(DiaryUnit.milliliters) }
            case .per100ml:
                units.append(DiaryUnit.milliliters)
                if food.densityGramsPerMl != nil { units.append(DiaryUnit.grams) }
            }
            if food.pieceGrams != nil { units.append(DiaryUnit.piece) }
            if food.sliceGrams != nil { units.append(DiaryUnit.slice) }
            return units
        }
    }

    /// A sensible starting amount: 100 g/ml for foods, 1 serving otherwise.
    public static func defaultQuantity(for unit: String) -> Double {
        switch unit {
        case DiaryUnit.grams, DiaryUnit.milliliters: 100
        default: 1
        }
    }

    /// Nutrients for `quantity` × `unit` of `source`, and how reliable they are.
    /// Throws when the amount cannot be calculated: the diary never stores a guess.
    public static func calculate(
        _ source: DiaryItemSource,
        quantity: Double,
        unit: String
    ) throws -> (nutrients: Nutrients, status: CalculationStatus) {
        guard quantity.isFinite, quantity > 0, quantity <= maximumQuantity else {
            throw NutriFitError.invalidInput(field: "Amount", reason: "Enter an amount greater than 0.")
        }
        switch source {
        case .food(let food):
            let line = IngredientLine(quantity: quantity, unit: unit, name: food.name)
            switch NutritionEngine.nutrition(of: line, food: food) {
            case .calculated(let nutrients, let estimated):
                return (nutrients, estimated ? .estimated : .complete)
            case .pending(let reason):
                throw NutriFitError.invalidInput(field: "Amount", reason: reason.message)
            }
        case .recipe(_, _, let perServing, let status):
            guard unit == DiaryUnit.serving else {
                throw NutriFitError.invalidInput(field: "Amount", reason: "Recipes are logged in servings.")
            }
            return (perServing.scaled(by: quantity), status ?? .complete)
        case .custom(let perServing):
            guard unit == DiaryUnit.serving else {
                throw NutriFitError.invalidInput(field: "Amount", reason: "Custom meals are logged in servings.")
            }
            return (perServing.scaled(by: quantity), .complete)
        }
    }

    /// "150 g", "1.5 servings", "2 pieces"
    public static func amountText(quantity: Double, unit: String) -> String {
        "\(NumberInput.text(quantity)) \(DiaryUnit.displayName(unit, quantity: quantity))"
    }
}

/// One diary entry as needed for summaries.
public struct DiaryLine: Hashable, Sendable {
    public var mealType: MealType
    public var nutrients: Nutrients
    public var status: CalculationStatus

    public init(mealType: MealType, nutrients: Nutrients, status: CalculationStatus = .complete) {
        self.mealType = mealType
        self.nutrients = nutrients
        self.status = status
    }
}

/// Totals of one day, per meal and overall. Water is never included.
public struct DaySummary: Hashable, Sendable {
    public var total: Nutrients
    public var byMeal: [MealType: Nutrients]
    public var entryCount: Int
    /// Some entries come from recipes with pending ingredients: real values are higher.
    public var hasPartialData: Bool
    /// Some entries were converted with average weights or densities.
    public var hasEstimatedData: Bool

    public init(lines: [DiaryLine]) {
        total = lines.map(\.nutrients).total()
        byMeal = Dictionary(grouping: lines, by: \.mealType).mapValues { $0.map(\.nutrients).total() }
        entryCount = lines.count
        hasPartialData = lines.contains { $0.status == .partial }
        hasEstimatedData = lines.contains { $0.status == .estimated }
    }

    public func total(for meal: MealType) -> Nutrients {
        byMeal[meal] ?? .zero
    }
}
