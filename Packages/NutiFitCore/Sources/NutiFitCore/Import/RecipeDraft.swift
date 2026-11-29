import Foundation

/// Fields the review screen flags when an import could not find them.
public enum RecipeField: String, CaseIterable, Sendable, Hashable {
    case title
    case description
    case ingredients
    case quantities
    case steps
    case prepTime
    case servings
    case source

    public var label: String {
        switch self {
        case .title: return "Title"
        case .description: return "Description"
        case .ingredients: return "Ingredients"
        case .quantities: return "Ingredient amounts"
        case .steps: return "Preparation"
        case .prepTime: return "Preparation time"
        case .servings: return "Servings"
        case .source: return "Source"
        }
    }
}

/// Nutrition printed by the recipe source, per serving. Any value may be absent.
/// Never applied automatically — the review screen offers it to the user.
public struct SourceNutrition: Hashable, Sendable {
    public var energyKcal: Double?
    public var protein: Double?
    public var carbohydrates: Double?
    public var fat: Double?

    public init(energyKcal: Double? = nil, protein: Double? = nil, carbohydrates: Double? = nil, fat: Double? = nil) {
        self.energyKcal = energyKcal
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
    }

    public var isEmpty: Bool { energyKcal == nil && protein == nil && carbohydrates == nil && fat == nil }

    /// All four values present → a complete set the user can adopt as manual values.
    public var complete: Macros? {
        guard let energyKcal, let protein, let carbohydrates, let fat else { return nil }
        return Macros(energyKcal: energyKcal, protein: protein, carbohydrates: carbohydrates, fat: fat)
    }
}

/// The result of any importer, before the user reviews it. Every source
/// (web page, social post, document, pasted text, Cookidoo) produces this same type.
public struct RecipeDraft: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var content: RecipeContent
    public var sourceNutrition: SourceNutrition?
    /// Messages for the user ("Instagram did not allow access…").
    public var notices: [String]

    public init(id: UUID = UUID(), content: RecipeContent, sourceNutrition: SourceNutrition? = nil, notices: [String] = []) {
        self.id = id
        self.content = content
        self.sourceNutrition = sourceNutrition
        self.notices = notices
    }

    /// Fields that the importer could not extract.
    public var missingFields: Set<RecipeField> {
        RecipeDraft.missingFields(in: content)
    }

    public static func missingFields(in content: RecipeContent) -> Set<RecipeField> {
        var missing = Set<RecipeField>()
        if content.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.insert(.title) }
        if content.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.insert(.description) }
        if content.ingredients.isEmpty { missing.insert(.ingredients) }
        if content.ingredients.contains(where: { $0.quantity == nil && !$0.isExcluded }) { missing.insert(.quantities) }
        if content.steps.isEmpty { missing.insert(.steps) }
        if content.prepMinutes == nil { missing.insert(.prepTime) }
        if content.servings == nil { missing.insert(.servings) }
        if content.source.url == nil && content.source.name == nil && content.source.platform != .manual { missing.insert(.source) }
        return missing
    }

    /// True when the importer found something worth reviewing.
    public var hasRecipeData: Bool {
        !content.ingredients.isEmpty || !content.steps.isEmpty
    }
}

/// Thermomix detection shared by importers.
public enum ThermomixDetector {
    public static func looksLikeThermomix(_ text: String) -> Bool {
        let patterns = [
            #"\bthermomix\b"#, #"\bcookidoo\b"#, #"\bvaroma\b"#, #"\btm ?[3-7]\b"#,
            #"\b(vel(ocidad)?|speed)\.? ?\d"#, #"\b\d+ ?(seg|sec|min)\.? ?/ ?(vel|speed)"#, #"\bgiro a la izquierda\b"#, #"\breverse\b.*\bspeed\b"#
        ]
        return patterns.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }
}
