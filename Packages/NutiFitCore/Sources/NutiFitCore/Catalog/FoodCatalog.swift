import Foundation

/// A ranked catalog search result.
public struct FoodMatch: Hashable, Sendable {
    public var food: FoodItem
    /// 0…1; 1 means the query equals a name or alias.
    public var score: Double
    /// True when every token of the query is found in the food's name or an alias.
    public var coversQuery: Bool
    public var isExact: Bool

    public init(food: FoodItem, score: Double, coversQuery: Bool, isExact: Bool) {
        self.food = food
        self.score = score
        self.coversQuery = coversQuery
        self.isExact = isExact
    }
}

/// Outcome of trying to link an ingredient name to a food.
public enum FoodResolution: Hashable, Sendable {
    /// Exactly one food is an exact match. Still shown to the user for confirmation.
    case unique(FoodItem)
    /// Several plausible foods (e.g. "chicken" → breast / thigh / drumstick, or raw vs cooked).
    /// The user must choose; NutiFit never picks one automatically.
    case ambiguous([FoodMatch])
    case notFound
}

/// The bundled, offline food catalog (values per 100 g / 100 ml).
public struct FoodCatalog: Sendable {
    public let foods: [FoodItem]
    public let version: Int
    public let sourceDescription: String
    private let index: [(food: FoodItem, names: [Set<String>])]

    public init(foods: [FoodItem], version: Int = 1, sourceDescription: String = "") {
        self.foods = foods
        self.version = version
        self.sourceDescription = sourceDescription
        self.index = foods.map { food in
            let names = ([food.name] + food.aliases).map { Set(TextNormalizer.tokens($0)) }.filter { !$0.isEmpty }
            return (food, names)
        }
    }

    public func food(withID id: String) -> FoodItem? {
        foods.first { $0.id == id }
    }

    /// Ranked search used by the food picker (supports prefixes for search-as-you-type).
    public func search(_ query: String, limit: Int = 25) -> [FoodMatch] {
        let queryTokens = Set(TextNormalizer.tokens(query, removing: TextNormalizer.ingredientDescriptors))
        guard !queryTokens.isEmpty else { return [] }

        var results: [FoodMatch] = []
        for entry in index {
            var best: FoodMatch?
            for nameTokens in entry.names {
                var matched = 0.0
                for token in queryTokens {
                    if nameTokens.contains(token) {
                        matched += 1
                    } else if token.count >= 3, nameTokens.contains(where: { $0.hasPrefix(token) }) {
                        matched += 0.8
                    }
                }
                guard matched > 0 else { continue }
                let coverage = matched / Double(queryTokens.count)
                let precision = min(1, matched / Double(nameTokens.count))
                let isExact = nameTokens == queryTokens
                let score = isExact ? 1 : 0.7 * coverage + 0.3 * precision
                let candidate = FoodMatch(food: entry.food, score: score, coversQuery: coverage >= 1, isExact: isExact)
                if best == nil || candidate.score > best!.score { best = candidate }
            }
            if let best { results.append(best) }
        }
        return Array(
            results
                .sorted { $0.score != $1.score ? $0.score > $1.score : $0.food.name < $1.food.name }
                .prefix(limit)
        )
    }

    /// Links an ingredient name to a food only when the match is unambiguous.
    ///
    /// `.unique` requires an exact name/alias match and no other food that also fully
    /// covers the query. This is what keeps "rice" (raw vs cooked) and "chicken"
    /// (several cuts) from being chosen automatically.
    public func resolve(_ ingredientName: String) -> FoodResolution {
        let cleaned = ingredientName.split(separator: ",").first.map(String.init) ?? ingredientName
        let matches = search(cleaned, limit: 12)
        guard !matches.isEmpty else { return .notFound }
        let exact = matches.filter(\.isExact)
        let covering = matches.filter(\.coversQuery)
        if exact.count == 1, covering.count == 1 {
            return .unique(exact[0].food)
        }
        let plausible = covering.isEmpty ? matches.filter { $0.score >= 0.35 } : covering
        return plausible.isEmpty ? .notFound : .ambiguous(plausible)
    }
}

// MARK: - Loading the bundled catalog

extension FoodCatalog {

    /// The catalog shipped in `Resources/FoodCatalog.json`. Loaded once.
    public static let bundled: FoodCatalog = {
        guard let url = Bundle.module.url(forResource: "FoodCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? FoodCatalog.decode(data) else {
            assertionFailure("FoodCatalog.json is missing or invalid")
            return FoodCatalog(foods: [])
        }
        return catalog
    }()

    /// Decodes the catalog JSON format (see `docs/ARCHITECTURE.md`).
    public static func decode(_ data: Data) throws -> FoodCatalog {
        let file = try JSONDecoder().decode(CatalogFile.self, from: data)
        let foods = try file.foods.map { try $0.foodItem(defaultSource: file.source) }
        return FoodCatalog(foods: foods, version: file.version, sourceDescription: file.source)
    }

    private struct CatalogFile: Decodable {
        var version: Int
        var source: String
        var foods: [CatalogEntry]
    }

    private struct CatalogEntry: Decodable {
        var id: String
        var name: String
        var state: FoodState
        var category: String
        var basis: NutritionBasis
        var kcal: Double
        var protein: Double
        var carbs: Double
        var fat: Double
        var density: Double?
        var portions: [Portion]?
        var aliases: [String]
        var ref: String

        struct Portion: Decodable {
            var unit: MeasurementUnit
            var label: String
            var amount: Double
        }

        func foodItem(defaultSource: String) throws -> FoodItem {
            let macros = Macros(energyKcal: kcal, protein: protein, carbohydrates: carbs, fat: fat)
            guard macros.isValid else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid values for \(id)"))
            }
            return FoodItem(
                id: id,
                name: name,
                state: state,
                category: category,
                basis: basis,
                per100: macros,
                densityGramsPerMl: density,
                portions: (portions ?? []).map { FoodPortion(unit: $0.unit, label: $0.label, amount: $0.amount) },
                aliases: aliases,
                source: NutritionSource(kind: .localCatalog, reference: id, detail: ref)
            )
        }
    }
}
