import Foundation

/// Rules for profiles.
public enum ProfileRules {
    /// One person per iPhone: each of the two users has the app on their own phone.
    public static let maximumProfiles = 1
    public static let maximumNameLength = 30

    /// Returns the trimmed name if it is acceptable.
    ///
    /// - Parameter existingNames: names of the *other* profiles; a new name may not
    ///   match any of them, ignoring case and accents.
    public static func validatedName(_ raw: String, existingNames: [String]) throws -> String {
        let name = try Validation.requiredText(raw, field: "Name", maximumLength: maximumNameLength)
        let key = Validation.comparisonKey(name)
        if existingNames.contains(where: { Validation.comparisonKey($0) == key }) {
            throw NutriFitError.invalidInput(field: "Name", reason: "Another profile already uses this name.")
        }
        return name
    }
}

/// Rules for diary entries.
public enum DiaryRules {
    public static let maximumNameLength = 120

    public static func validatedName(_ raw: String) throws -> String {
        try Validation.requiredText(raw, field: "Name", maximumLength: maximumNameLength)
    }
}

/// Rules for water records.
public enum WaterRules {
    /// Upper bound for a single record, to catch typing mistakes (for example 25000 ml).
    public static let maximumMillilitersPerEntry: Double = 5_000

    public static func validatedAmount(_ milliliters: Double) throws -> Double {
        guard milliliters.isFinite, milliliters > 0 else {
            throw NutriFitError.invalidInput(field: "Amount", reason: "Enter an amount greater than 0 ml.")
        }
        guard milliliters <= maximumMillilitersPerEntry else {
            throw NutriFitError.invalidInput(
                field: "Amount",
                reason: "A single entry can be at most \(Int(maximumMillilitersPerEntry)) ml."
            )
        }
        return milliliters
    }
}

/// Rules for shared library recipes.
public enum RecipeRules {
    public static let maximumTitleLength = 150

    public static func validatedTitle(_ raw: String) throws -> String {
        try Validation.requiredText(raw, field: "Title", maximumLength: maximumTitleLength)
    }
}

/// General-purpose validation helpers.
public enum Validation {
    /// Trims whitespace and checks the text is present and not too long.
    public static func requiredText(_ raw: String, field: String, maximumLength: Int) throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw NutriFitError.invalidInput(field: field, reason: "This field is required.")
        }
        guard text.count <= maximumLength else {
            throw NutriFitError.invalidInput(field: field, reason: "Use at most \(maximumLength) characters.")
        }
        return text
    }

    /// Checks that energy and macronutrients are finite and not negative.
    public static func validatedNutrients(_ nutrients: Nutrients) throws -> Nutrients {
        guard nutrients.isValid else {
            throw NutriFitError.invalidInput(
                field: "Nutrition",
                reason: "Calories and macronutrients must be numbers of 0 or more."
            )
        }
        return nutrients
    }

    /// Text normalised for comparisons: case-, accent- and whitespace-insensitive.
    public static func comparisonKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
