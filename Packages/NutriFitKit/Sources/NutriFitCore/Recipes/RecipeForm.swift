import Foundation

/// Parses numbers typed by the user. Accepts a dot or a comma as decimal
/// separator ("12.5", "12,5"). Empty text means "no value".
public enum NumberInput {
    public static func decimal(_ text: String, field: String) throws -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return nil
        }
        guard trimmed.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }),
              trimmed.filter({ $0 == "." || $0 == "," }).count <= 1,
              let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")),
              value.isFinite else {
            throw NutriFitError.invalidInput(field: field, reason: "Enter a number, for example 12.5.")
        }
        return value
    }

    public static func integer(_ text: String, field: String) throws -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return nil
        }
        guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(trimmed) else {
            throw NutriFitError.invalidInput(field: field, reason: "Enter a whole number.")
        }
        return value
    }

    /// Text for an editable field: "12.5", "200", "" for nil. Full precision up to 3 decimals.
    public static func text(_ value: Double?) -> String {
        value.map(IngredientLineParser.format) ?? ""
    }

    public static func text(_ value: Int?) -> String {
        value.map(String.init) ?? ""
    }
}

/// The recipe editor's fields as typed (text), and their conversion to a draft.
public struct RecipeForm: Hashable, Sendable {
    public var title = ""
    public var summary = ""
    public var category: RecipeCategory = .meals
    public var mealType: MealType?
    public var servings = 1
    public var prepMinutes = ""
    public var ingredients = ""
    public var instructions = ""
    public var nutritionBasis: NutritionBasis = .perServing
    public var energyKcal = ""
    public var protein = ""
    public var carbohydrates = ""
    public var fat = ""
    public var source = ""
    public var notes = ""
    public var isFavorite = false
    public var imageData: Data?

    public init() {}

    public init(draft: RecipeDraft) {
        title = draft.title
        summary = draft.summary
        category = draft.category
        mealType = draft.mealType
        servings = draft.servings
        prepMinutes = NumberInput.text(draft.prepMinutes)
        ingredients = IngredientLineParser.format(draft.ingredients)
        instructions = draft.instructions
        if let nutrition = draft.nutrition {
            nutritionBasis = nutrition.basis
            energyKcal = NumberInput.text(nutrition.values.energyKcal)
            protein = NumberInput.text(nutrition.values.protein)
            carbohydrates = NumberInput.text(nutrition.values.carbohydrates)
            fat = NumberInput.text(nutrition.values.fat)
        }
        source = draft.source
        notes = draft.notes
        isFavorite = draft.isFavorite
        imageData = draft.imageData
    }

    /// Nutrition from the four fields: nil if all are empty, an error if some are
    /// missing or not numbers.
    public func nutrition() throws -> RecipeNutrition? {
        try RecipeNutrition.fromInput(
            energyKcal: NumberInput.decimal(energyKcal, field: "Calories"),
            protein: NumberInput.decimal(protein, field: "Protein"),
            carbohydrates: NumberInput.decimal(carbohydrates, field: "Carbohydrates"),
            fat: NumberInput.decimal(fat, field: "Fat"),
            basis: nutritionBasis
        )
    }

    /// A validated draft, or the first problem found.
    public func makeDraft() throws -> RecipeDraft {
        try RecipeDraft(
            title: title,
            summary: summary,
            category: category,
            mealType: mealType,
            servings: servings,
            prepMinutes: NumberInput.integer(prepMinutes, field: "Preparation time"),
            ingredients: IngredientLineParser.parseList(ingredients),
            instructions: instructions,
            nutrition: nutrition(),
            source: source,
            notes: notes,
            isFavorite: isFavorite,
            imageData: imageData
        ).validated()
    }
}
