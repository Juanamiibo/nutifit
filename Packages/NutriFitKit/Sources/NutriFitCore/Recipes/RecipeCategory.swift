/// Category used by earlier versions (Breakfasts, Meals, Dinners, Thermomix).
/// Recipes now carry meal tags (`MealType`, several allowed) and a
/// `PrepMethod`; this type only exists to migrate recipes saved before.
public enum RecipeCategory: String, CaseIterable, Codable, Sendable {
    case breakfasts
    case meals
    case dinners

    /// Raw value used by versions that stored Thermomix as a category.
    public static let legacyThermomixRawValue = "thermomix"

    /// Meal tags equivalent to a stored category and meal type.
    public static func legacyMealTags(categoryRaw: String, mealTypeRaw: String?) -> Set<MealType> {
        var tags = Set<MealType>()
        switch categoryRaw {
        case RecipeCategory.breakfasts.rawValue: tags.insert(.breakfast)
        case RecipeCategory.dinners.rawValue: tags.insert(.dinner)
        case RecipeCategory.meals.rawValue: tags.insert(.lunch)
        default: break
        }
        if let meal = mealTypeRaw.flatMap(MealType.init(rawValue:)) {
            tags.insert(meal)
        }
        return tags
    }
}

/// Meal tags stored as text: "breakfast,dinner".
public enum MealTags {
    public static func encode(_ meals: Set<MealType>) -> String {
        sorted(meals).map(\.rawValue).joined(separator: ",")
    }

    public static func decode(_ text: String) -> Set<MealType> {
        Set(text.split(separator: ",").compactMap { MealType(rawValue: String($0)) })
    }

    /// In day order: Breakfast, Lunch, Snack, Dinner.
    public static func sorted(_ meals: Set<MealType>) -> [MealType] {
        meals.sorted { $0.dayOrder < $1.dayOrder }
    }

    /// "Breakfast, Dinner"
    public static func displayText(_ meals: Set<MealType>) -> String {
        sorted(meals).map(\.displayName).joined(separator: ", ")
    }
}

/// How a recipe is cooked.
public enum PrepMethod: String, CaseIterable, Codable, Sendable, Identifiable {
    case thermomix
    case airFryer
    case oven
    case stovetop
    case microwave
    case grill
    case slowCooker
    case noCook

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .thermomix: "Thermomix"
        case .airFryer: "Air Fryer"
        case .oven: "Oven"
        case .stovetop: "Stovetop"
        case .microwave: "Microwave"
        case .grill: "Grill"
        case .slowCooker: "Slow Cooker"
        case .noCook: "No Cooking"
        }
    }
}

/// Which part of the library is being browsed.
public enum RecipeScope: Hashable, Sendable, Identifiable {
    case all
    case favorites
    case meal(MealType)

    public static let allScopes: [RecipeScope] = [.all, .favorites] + MealType.allCases.map { .meal($0) }

    public var id: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .meal(let meal): meal.rawValue
        }
    }

    public var displayName: String {
        switch self {
        case .all: "All"
        case .favorites: "Favorites"
        case .meal(let meal): meal.displayName
        }
    }
}
