/// Whether manually entered nutrition values describe one serving or the whole recipe.
public enum NutritionBasis: String, CaseIterable, Codable, Sendable, Identifiable {
    case perServing
    case wholeRecipe

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .perServing: "Per Serving"
        case .wholeRecipe: "Whole Recipe"
        }
    }
}

/// Nutrition of a recipe as the user entered it, plus the basis it was entered on.
///
/// The entered values are stored unchanged (no conversion, no rounding); totals
/// and per-serving values are derived when needed:
/// - entered for the whole recipe: changing the servings keeps the totals and
///   recalculates the value per serving;
/// - entered per serving: the value per serving stays as entered.
public struct RecipeNutrition: Hashable, Sendable, Codable {
    public var values: Nutrients
    public var basis: NutritionBasis

    public init(values: Nutrients, basis: NutritionBasis) {
        self.values = values
        self.basis = basis
    }

    public func total(servings: Int) -> Nutrients {
        switch basis {
        case .wholeRecipe: values
        case .perServing: values.scaled(by: Double(max(servings, 1)))
        }
    }

    public func perServing(servings: Int) -> Nutrients {
        switch basis {
        case .perServing: values
        case .wholeRecipe: values.scaled(by: 1 / Double(max(servings, 1)))
        }
    }

    /// Builds nutrition from the four editor fields.
    ///
    /// - Returns: nil when all four are empty (nutrition unknown).
    /// - Throws: when only some are filled in or a value is invalid; partial data is
    ///   never presented as a complete calculation.
    public static func fromInput(
        energyKcal: Double?,
        protein: Double?,
        carbohydrates: Double?,
        fat: Double?,
        basis: NutritionBasis
    ) throws -> RecipeNutrition? {
        let fields = [energyKcal, protein, carbohydrates, fat]
        if fields.allSatisfy({ $0 == nil }) {
            return nil
        }
        guard let energyKcal, let protein, let carbohydrates, let fat else {
            throw NutriFitError.invalidInput(
                field: "Nutrition",
                reason: "Enter calories, protein, carbohydrates and fat, or leave all four empty."
            )
        }
        let values = try Validation.validatedNutrients(
            Nutrients(energyKcal: energyKcal, protein: protein, carbohydrates: carbohydrates, fat: fat)
        )
        return RecipeNutrition(values: values, basis: basis)
    }
}

/// Where a recipe's stored nutrition comes from.
public enum RecipeNutritionSource: String, Codable, Sendable {
    /// Typed by the user (or imported). Never overwritten automatically.
    case manual
    /// Copied from the ingredient calculation when the user chose to.
    case calculated
}
