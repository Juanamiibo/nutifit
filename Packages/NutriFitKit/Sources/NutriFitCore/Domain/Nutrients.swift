import Foundation

/// Energy and macronutrients of an amount of food.
///
/// Values are kept at full `Double` precision. Rounding is a presentation concern
/// and must never be applied before summing or scaling.
public struct Nutrients: Hashable, Sendable, Codable {
    /// Energy in kilocalories.
    public var energyKcal: Double
    /// Protein in grams.
    public var protein: Double
    /// Carbohydrates in grams.
    public var carbohydrates: Double
    /// Fat in grams.
    public var fat: Double

    public init(energyKcal: Double, protein: Double, carbohydrates: Double, fat: Double) {
        self.energyKcal = energyKcal
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
    }

    public static let zero = Nutrients(energyKcal: 0, protein: 0, carbohydrates: 0, fat: 0)

    /// True when every value is a finite, non-negative number.
    public var isValid: Bool {
        [energyKcal, protein, carbohydrates, fat].allSatisfy { $0.isFinite && $0 >= 0 }
    }

    /// The same nutrients multiplied by `factor` (for example 0.5 for half a serving).
    public func scaled(by factor: Double) -> Nutrients {
        Nutrients(
            energyKcal: energyKcal * factor,
            protein: protein * factor,
            carbohydrates: carbohydrates * factor,
            fat: fat * factor
        )
    }

    public static func + (lhs: Nutrients, rhs: Nutrients) -> Nutrients {
        Nutrients(
            energyKcal: lhs.energyKcal + rhs.energyKcal,
            protein: lhs.protein + rhs.protein,
            carbohydrates: lhs.carbohydrates + rhs.carbohydrates,
            fat: lhs.fat + rhs.fat
        )
    }

    public static func += (lhs: inout Nutrients, rhs: Nutrients) {
        lhs = lhs + rhs
    }
}

extension Sequence where Element == Nutrients {
    /// Sum of all elements; `.zero` for an empty sequence.
    public func total() -> Nutrients {
        reduce(.zero, +)
    }
}
