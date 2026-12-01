/// Main category of a recipe in the shared library.
/// "Favorites" is not a category: it is any recipe marked as favorite.
public enum RecipeCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case breakfasts
    case meals
    case dinners
    case thermomix

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .breakfasts: "Breakfasts"
        case .meals: "Meals"
        case .dinners: "Dinners"
        case .thermomix: "Thermomix"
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
