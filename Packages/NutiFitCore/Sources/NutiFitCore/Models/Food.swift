import Foundation

/// Preparation state of a food. Raw and cooked values are never mixed:
/// they are separate catalog entries with separate nutrition data.
public enum FoodState: String, Codable, Sendable, CaseIterable {
    case raw
    /// Dry, uncooked grains, pasta and legumes.
    case uncooked
    case cooked
    /// Foods where state does not apply (oils, dairy, canned goods…).
    case notApplicable

    public var label: String {
        switch self {
        case .raw: return "Raw"
        case .uncooked: return "Uncooked (dry)"
        case .cooked: return "Cooked"
        case .notApplicable: return "Not applicable"
        }
    }
}

/// What 100 units of the reference amount mean for a food.
public enum NutritionBasis: String, Codable, Sendable, CaseIterable {
    case per100g
    case per100ml

    public var baseUnit: MeasurementUnit {
        switch self {
        case .per100g: return .gram
        case .per100ml: return .milliliter
        }
    }

    public var dimension: UnitDimension { baseUnit.dimension }

    public var label: String {
        switch self {
        case .per100g: return "per 100 g"
        case .per100ml: return "per 100 ml"
        }
    }
}

/// Where a nutrition value came from.
public enum NutritionSourceKind: String, Codable, Sendable {
    case localCatalog
    case openFoodFacts
    case userEntered
    /// Values printed by the recipe source (website, post…), confirmed by the user.
    case recipeSource
}

public struct NutritionSource: Codable, Hashable, Sendable {
    public var kind: NutritionSourceKind
    /// Catalog id, Open Food Facts barcode or source URL.
    public var reference: String?
    /// Human-readable reference, e.g. the original database description.
    public var detail: String?
    public var retrievedAt: Date?

    public init(kind: NutritionSourceKind, reference: String? = nil, detail: String? = nil, retrievedAt: Date? = nil) {
        self.kind = kind
        self.reference = reference
        self.detail = detail
        self.retrievedAt = retrievedAt
    }

    public static let userEntered = NutritionSource(kind: .userEntered)

    public var displayName: String {
        switch kind {
        case .localCatalog: return "NutiFit catalog"
        case .openFoodFacts: return "Open Food Facts"
        case .userEntered: return "Entered manually"
        case .recipeSource: return "Recipe source"
        }
    }
}

/// A food-specific weight (or volume) for a unit that cannot be converted generically,
/// e.g. "1 large egg ≈ 50 g" or "1 cup of flour ≈ 125 g".
public struct FoodPortion: Codable, Hashable, Sendable {
    /// The unit this portion defines (piece, slice, clove, cup, tablespoon…).
    public var unit: MeasurementUnit
    /// Short label shown to the user, e.g. "large egg".
    public var label: String
    /// Amount of one unit expressed in the food's basis unit (grams or millilitres).
    public var amount: Double

    public init(unit: MeasurementUnit, label: String, amount: Double) {
        self.unit = unit
        self.label = label
        self.amount = amount
    }
}

/// Nutrition data for a single food, normalised per 100 g or per 100 ml.
public struct FoodItem: Codable, Hashable, Sendable, Identifiable {
    /// Stable identifier: catalog slug, `off:<barcode>` or `custom:<uuid>`.
    public var id: String
    public var name: String
    public var brand: String?
    public var state: FoodState
    public var category: String?
    public var basis: NutritionBasis
    /// Nutrients per 100 g or 100 ml (see `basis`).
    public var per100: Macros
    /// Grams per millilitre, when known from a reliable source.
    public var densityGramsPerMl: Double?
    /// Typical weights for count units and household measures. Always approximate.
    public var portions: [FoodPortion]
    /// Size of one declared serving in basis units (from packaging or the user).
    public var servingSize: Double?
    /// Alternative names used for matching (English and Spanish).
    public var aliases: [String]
    public var source: NutritionSource

    public init(
        id: String,
        name: String,
        brand: String? = nil,
        state: FoodState = .notApplicable,
        category: String? = nil,
        basis: NutritionBasis = .per100g,
        per100: Macros,
        densityGramsPerMl: Double? = nil,
        portions: [FoodPortion] = [],
        servingSize: Double? = nil,
        aliases: [String] = [],
        source: NutritionSource
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.state = state
        self.category = category
        self.basis = basis
        self.per100 = per100
        self.densityGramsPerMl = densityGramsPerMl
        self.portions = portions
        self.servingSize = servingSize
        self.aliases = aliases
        self.source = source
    }

    /// Name with brand, e.g. "Greek yogurt (Brand)".
    public var displayName: String {
        if let brand, !brand.isEmpty { return "\(name) (\(brand))" }
        return name
    }

    /// The portion defined for `unit`, if any.
    public func portion(for unit: MeasurementUnit) -> FoodPortion? {
        portions.first { $0.unit == unit }
    }
}
