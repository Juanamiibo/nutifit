import Foundation

/// Meals of the day used by the diary and by the recipe "Meal Type" filter.
public enum MealType: String, Codable, Sendable, CaseIterable, Identifiable {
    case breakfast
    case lunch
    case snack
    case dinner

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .breakfast: return "Breakfast"
        case .lunch: return "Lunch"
        case .snack: return "Snack"
        case .dinner: return "Dinner"
        }
    }

    public var systemImage: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .snack: return "carrot"
        case .dinner: return "moon.stars"
        }
    }

    /// Default reminder time, minutes after midnight.
    public var defaultReminderMinutes: Int {
        switch self {
        case .breakfast: return 8 * 60
        case .lunch: return 13 * 60 + 30
        case .snack: return 17 * 60
        case .dinner: return 21 * 60
        }
    }
}

/// Library categories. "Favorites" is not stored here: it is personal and lives in
/// each profile's private data.
public enum RecipeCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case breakfasts
    case meals
    case dinners
    case thermomix

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .breakfasts: return "Breakfasts"
        case .meals: return "Meals"
        case .dinners: return "Dinners"
        case .thermomix: return "Thermomix"
        }
    }

    public var systemImage: String {
        switch self {
        case .breakfasts: return "cup.and.saucer"
        case .meals: return "fork.knife"
        case .dinners: return "moon"
        case .thermomix: return "dial.medium"
        }
    }
}

/// Personal goal label. NutiFit never derives targets from it.
public enum NutritionGoal: String, Codable, Sendable, CaseIterable, Identifiable {
    case muscleGain
    case maintenance
    case weightLoss

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .muscleGain: return "Muscle Gain"
        case .maintenance: return "Maintenance"
        case .weightLoss: return "Weight Loss"
        }
    }
}

/// Where a recipe originally came from.
public enum SourcePlatform: String, Codable, Sendable, CaseIterable {
    case manual
    case website
    case youtube
    case instagram
    case tiktok
    case cookidoo
    case document
    case pastedText

    public var label: String {
        switch self {
        case .manual: return "Created in NutiFit"
        case .website: return "Website"
        case .youtube: return "YouTube"
        case .instagram: return "Instagram"
        case .tiktok: return "TikTok"
        case .cookidoo: return "Cookidoo"
        case .document: return "Document"
        case .pastedText: return "Pasted text"
        }
    }

    public var isSocial: Bool {
        self == .youtube || self == .instagram || self == .tiktok
    }
}

public struct RecipeSource: Codable, Hashable, Sendable {
    public var platform: SourcePlatform
    public var url: String?
    /// Site, channel or document name.
    public var name: String?
    /// Author or creator.
    public var author: String?

    public init(platform: SourcePlatform, url: String? = nil, name: String? = nil, author: String? = nil) {
        self.platform = platform
        self.url = url
        self.name = name
        self.author = author
    }
}

/// One line of a recipe's ingredient list.
public struct RecipeIngredient: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// Text exactly as imported or typed. Kept for reference during review.
    public var originalText: String
    public var name: String
    /// `nil` means the amount is unknown ("to taste", range, not stated).
    public var quantity: Double?
    public var unit: MeasurementUnit?
    /// Unit text that could not be recognised, kept so the user can see it.
    public var unrecognizedUnit: String?
    /// Snapshot of the linked food's nutrition. Stored inside the recipe so the
    /// recipe stays self-contained (offline, and for the other iPhone).
    public var food: FoodItem?
    /// Nutrition for this whole line entered by the user, used when no food is linked.
    public var manualMacros: Macros?
    /// Ingredient deliberately left out of the calculation (e.g. "salt to taste").
    public var isExcluded: Bool
    /// Free note: preparation ("diced"), range found in the source ("1–2"), etc.
    public var note: String?

    public init(
        id: UUID = UUID(),
        originalText: String = "",
        name: String,
        quantity: Double? = nil,
        unit: MeasurementUnit? = nil,
        unrecognizedUnit: String? = nil,
        food: FoodItem? = nil,
        manualMacros: Macros? = nil,
        isExcluded: Bool = false,
        note: String? = nil
    ) {
        self.id = id
        self.originalText = originalText
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.unrecognizedUnit = unrecognizedUnit
        self.food = food
        self.manualMacros = manualMacros
        self.isExcluded = isExcluded
        self.note = note
    }

    /// "150 g", "2 pc", or "—" when unknown.
    public var amountDescription: String {
        guard let quantity else { return note ?? "Amount missing" }
        if let unit { return unit.format(quantity) }
        if let unrecognizedUnit { return "\(NumberFormatting.quantity(quantity)) \(unrecognizedUnit)" }
        return NumberFormatting.quantity(quantity)
    }
}

/// Whether the recipe's nutrition is calculated from ingredients or entered by hand.
public enum NutritionMode: Codable, Hashable, Sendable {
    case calculated
    /// Values per serving entered (or confirmed from the source) by the user.
    /// Preserved until the user explicitly chooses to recalculate.
    case manual(perServing: Macros, source: NutritionSource)

    public var isManual: Bool {
        if case .manual = self { return true }
        return false
    }
}

/// The single internal representation of a recipe, whatever its origin
/// (manual entry, website, social post, document, Cookidoo).
///
/// It is a value type so it can be diffed, encoded into a CloudKit record and
/// compared during conflict resolution.
public struct RecipeContent: Codable, Hashable, Sendable {
    public var title: String
    public var summary: String
    public var ingredients: [RecipeIngredient]
    public var steps: [String]
    /// Number of servings the ingredient list makes. `nil` while unknown (imports).
    public var servings: Double?
    /// Total time to prepare the recipe, in minutes.
    public var prepMinutes: Int?
    public var categories: [RecipeCategory]
    public var mealTypes: [MealType]
    public var source: RecipeSource
    public var nutritionMode: NutritionMode
    /// Weight of the finished dish, if the user weighed it. Enables logging by grams.
    public var totalWeightGrams: Double?

    public init(
        title: String = "",
        summary: String = "",
        ingredients: [RecipeIngredient] = [],
        steps: [String] = [],
        servings: Double? = nil,
        prepMinutes: Int? = nil,
        categories: [RecipeCategory] = [],
        mealTypes: [MealType] = [],
        source: RecipeSource = RecipeSource(platform: .manual),
        nutritionMode: NutritionMode = .calculated,
        totalWeightGrams: Double? = nil
    ) {
        self.title = title
        self.summary = summary
        self.ingredients = ingredients
        self.steps = steps
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.categories = categories
        self.mealTypes = mealTypes
        self.source = source
        self.nutritionMode = nutritionMode
        self.totalWeightGrams = totalWeightGrams
    }

    /// Problems that prevent saving. Nutrition gaps do not block saving; they are shown as status.
    public var validationErrors: [String] {
        var errors: [String] = []
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Enter a recipe name.")
        }
        if let servings {
            if !(servings > 0) || !servings.isFinite { errors.append("Servings must be greater than zero.") }
        } else {
            errors.append("Enter the number of servings.")
        }
        if let prepMinutes, prepMinutes < 0 {
            errors.append("Preparation time cannot be negative.")
        }
        for ingredient in ingredients {
            if let quantity = ingredient.quantity, !(quantity > 0) || !quantity.isFinite {
                errors.append("“\(ingredient.name)” has an invalid amount.")
            }
            if let manual = ingredient.manualMacros, !manual.isValid {
                errors.append("“\(ingredient.name)” has invalid nutrition values.")
            }
        }
        if case .manual(let perServing, _) = nutritionMode, !perServing.isValid {
            errors.append("Manual nutrition values must be zero or greater.")
        }
        return errors
    }
}
