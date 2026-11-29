import Foundation

/// The four nutrients NutiFit tracks in this version.
///
/// Units are fixed: energy in kilocalories, macronutrients in grams.
/// Values are always stored with full `Double` precision; rounding happens only
/// for display (see `NutritionRounding`), never before summing.
public struct Macros: Codable, Hashable, Sendable {
    public var energyKcal: Double
    public var protein: Double
    public var carbohydrates: Double
    public var fat: Double

    public init(energyKcal: Double = 0, protein: Double = 0, carbohydrates: Double = 0, fat: Double = 0) {
        self.energyKcal = energyKcal
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
    }

    public static let zero = Macros()

    public static func + (lhs: Macros, rhs: Macros) -> Macros {
        Macros(
            energyKcal: lhs.energyKcal + rhs.energyKcal,
            protein: lhs.protein + rhs.protein,
            carbohydrates: lhs.carbohydrates + rhs.carbohydrates,
            fat: lhs.fat + rhs.fat
        )
    }

    public static func += (lhs: inout Macros, rhs: Macros) {
        lhs = lhs + rhs
    }

    /// Multiplies every nutrient by `factor` (e.g. `amount / 100` or a number of servings).
    public func scaled(by factor: Double) -> Macros {
        Macros(
            energyKcal: energyKcal * factor,
            protein: protein * factor,
            carbohydrates: carbohydrates * factor,
            fat: fat * factor
        )
    }

    /// `true` when every value is a finite, non-negative number.
    public var isValid: Bool {
        [energyKcal, protein, carbohydrates, fat].allSatisfy { $0.isFinite && $0 >= 0 }
    }

    /// `true` when every value is exactly zero (e.g. salt, water).
    public var isZero: Bool {
        energyKcal == 0 && protein == 0 && carbohydrates == 0 && fat == 0
    }

    /// Display-rounded copy: energy to whole kcal, macros to one decimal.
    public func rounded() -> Macros {
        Macros(
            energyKcal: NutritionRounding.kcal(energyKcal),
            protein: NutritionRounding.grams(protein),
            carbohydrates: NutritionRounding.grams(carbohydrates),
            fat: NutritionRounding.grams(fat)
        )
    }

    public static func sum<S: Sequence>(_ values: S) -> Macros where S.Element == Macros {
        values.reduce(.zero, +)
    }
}

/// How trustworthy a nutrition figure is.
///
/// Ordered by severity so combining statuses is simply `max`:
/// `complete < estimated < partial`.
public enum NutritionStatus: String, Codable, Sendable, CaseIterable, Comparable {
    /// Every contributing item has sufficient data and only exact conversions were used.
    case complete
    /// All items have data, but at least one value relies on an approximate
    /// conversion (density, typical piece weight, cup size).
    case estimated
    /// At least one item has no usable nutrition data or no usable quantity.
    /// Totals only include the items that could be calculated.
    case partial

    private var severity: Int {
        switch self {
        case .complete: return 0
        case .estimated: return 1
        case .partial: return 2
        }
    }

    public static func < (lhs: NutritionStatus, rhs: NutritionStatus) -> Bool {
        lhs.severity < rhs.severity
    }

    /// The least trustworthy of the given statuses (`.complete` for an empty sequence).
    public static func combined<S: Sequence>(_ statuses: S) -> NutritionStatus where S.Element == NutritionStatus {
        statuses.max() ?? .complete
    }

    public var label: String {
        switch self {
        case .complete: return "Complete"
        case .estimated: return "Estimated"
        case .partial: return "Partial"
        }
    }

    public var explanation: String {
        switch self {
        case .complete:
            return "All ingredients have nutrition data and exact amounts."
        case .estimated:
            return "Some values use approximate conversions (density, typical piece weight or cup size)."
        case .partial:
            return "Some ingredients are missing nutrition data or amounts. Totals only include what could be calculated."
        }
    }
}

/// Deterministic rounding used everywhere values are displayed or exported.
///
/// Uses "round half away from zero" (schoolbook rounding). A tiny pre-rounding step
/// removes binary floating point noise so that, for example, 2.45 rounds to 2.5
/// even though `2.45` is stored as 2.4499999….
public enum NutritionRounding {
    public static func round(_ value: Double, decimals: Int) -> Double {
        guard value.isFinite else { return value }
        let multiplier = pow(10.0, Double(decimals))
        // Clean representation error at 1e-9 relative to the target precision.
        let cleaned = (value * multiplier * 1_000_000).rounded() / 1_000_000
        return cleaned.rounded(.toNearestOrAwayFromZero) / multiplier
    }

    /// Energy is shown in whole kilocalories.
    public static func kcal(_ value: Double) -> Double { round(value, decimals: 0) }

    /// Macronutrients are shown with one decimal.
    public static func grams(_ value: Double) -> Double { round(value, decimals: 1) }

    /// Water and other volumes are shown in whole millilitres.
    public static func milliliters(_ value: Double) -> Double { round(value, decimals: 0) }
}
