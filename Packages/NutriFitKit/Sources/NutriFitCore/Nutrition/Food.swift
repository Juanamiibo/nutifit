import Foundation

/// Preparation state of a food. Raw and cooked values differ (water, fat), so the
/// state is always shown when choosing a food.
public enum FoodState: String, CaseIterable, Codable, Sendable {
    case raw
    case cooked
    case canned
    case processed
    case unspecified

    public var displayName: String {
        switch self {
        case .raw: "Raw"
        case .cooked: "Cooked"
        case .canned: "Canned"
        case .processed: "Processed"
        case .unspecified: "Not specified"
        }
    }
}

/// Where a food's nutrition values come from.
public enum FoodSource: String, Codable, Sendable {
    case usda
    case openFoodFacts
    case manual

    public var displayName: String {
        switch self {
        case .usda: "USDA FoodData Central"
        case .openFoodFacts: "Open Food Facts"
        case .manual: "Entered manually"
        }
    }
}

/// Whether values are per 100 g or per 100 ml.
public enum FoodBasis: String, CaseIterable, Codable, Sendable, Identifiable {
    case per100g
    case per100ml

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .per100g: "per 100 g"
        case .per100ml: "per 100 ml"
        }
    }
}

/// A food with its nutrition values normalised per 100 g or 100 ml.
///
/// Conversions between mass and volume use `densityGramsPerMl` only when it is
/// known; 100 ml is never assumed to weigh 100 g.
public struct Food: Hashable, Sendable, Codable, Identifiable {
    /// "usda:<fdc id>", "off:<barcode>" or "manual:<uuid>".
    public var id: String
    public var name: String
    /// Other names used for searching (Spanish names, plurals, synonyms).
    public var aliases: [String]
    public var state: FoodState
    public var basis: FoodBasis
    public var per100: Nutrients
    public var densityGramsPerMl: Double?
    /// Weight of one unit ("1 large egg"), used for counts such as "2 eggs".
    public var pieceGrams: Double?
    /// What one unit is, for transparency ("1 large").
    public var pieceLabel: String?
    /// Weight of one slice, used for "2 slices bread".
    public var sliceGrams: Double?
    public var source: FoodSource
    /// Exact origin of the values (database and record).
    public var reference: String

    public init(
        id: String,
        name: String,
        aliases: [String] = [],
        state: FoodState = .unspecified,
        basis: FoodBasis = .per100g,
        per100: Nutrients,
        densityGramsPerMl: Double? = nil,
        pieceGrams: Double? = nil,
        pieceLabel: String? = nil,
        sliceGrams: Double? = nil,
        source: FoodSource,
        reference: String
    ) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.state = state
        self.basis = basis
        self.per100 = per100
        self.densityGramsPerMl = densityGramsPerMl
        self.pieceGrams = pieceGrams
        self.pieceLabel = pieceLabel
        self.sliceGrams = sliceGrams
        self.source = source
        self.reference = reference
    }

    /// A food whose values the user typed in.
    public static func manual(
        name: String,
        basis: FoodBasis,
        per100: Nutrients,
        pieceGrams: Double? = nil
    ) throws -> Food {
        let validName = try Validation.requiredText(name, field: "Name", maximumLength: 120)
        let validValues = try Validation.validatedNutrients(per100)
        if let pieceGrams, !(pieceGrams.isFinite && pieceGrams > 0) {
            throw NutriFitError.invalidInput(field: "Weight of one piece", reason: "Enter a weight greater than 0 g.")
        }
        return Food(
            id: "manual:\(UUID().uuidString)",
            name: validName,
            basis: basis,
            per100: validValues,
            pieceGrams: pieceGrams,
            pieceLabel: pieceGrams == nil ? nil : "1 piece (entered manually)",
            source: .manual,
            reference: "Entered manually"
        )
    }

    /// "365 kcal per 100 g"
    public var energySummary: String {
        "\(NutritionFormat.kcal(per100.energyKcal)) \(basis.displayName)"
    }

    /// Stable JSON form, used to keep a copy of the food with each ingredient.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decoded(from data: Data) -> Food? {
        try? JSONDecoder().decode(Food.self, from: data)
    }
}
