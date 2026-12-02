/// Main category of a recipe in the shared library.
/// "Favorites" is not a category: it is any recipe marked as favorite.
/// (Thermomix was a category before; it is now a `PrepMethod`.)
public enum RecipeCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case breakfasts
    case meals
    case dinners

    /// Raw value used by versions that stored Thermomix as a category.
    public static let legacyThermomixRawValue = "thermomix"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .breakfasts: "Breakfasts"
        case .meals: "Meals"
        case .dinners: "Dinners"
        }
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
    case category(RecipeCategory)

    public static let allScopes: [RecipeScope] = [.all, .favorites] + RecipeCategory.allCases.map { .category($0) }

    public var id: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .category(let category): category.rawValue
        }
    }

    public var displayName: String {
        switch self {
        case .all: "All"
        case .favorites: "Favorites"
        case .category(let category): category.displayName
        }
    }
}
