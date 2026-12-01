/// The local food catalog (works offline). See `FoodCatalogData` for the source.
public enum FoodCatalog {
    public static let foods: [Food] = FoodCatalogData.foods

    public static func food(id: String) -> Food? {
        foods.first { $0.id == id }
    }

    /// Foods whose name or aliases match `query`, best matches first.
    ///
    /// Only *suggests*: the user always picks the food. Matching ignores case,
    /// accents and a trailing plural "s".
    public static func search(_ query: String, limit: Int = 20) -> [Food] {
        let words = normalizedWords(query)
        guard !words.isEmpty else {
            return []
        }
        let phrase = words.joined(separator: " ")
        let scored: [(food: Food, score: Int)] = foods.compactMap { food in
            let names = ([food.name] + food.aliases).map { normalizedWords($0) }
            var best = 0
            for name in names {
                let joined = name.joined(separator: " ")
                if joined == phrase {
                    best = max(best, 100)
                } else if joined.hasPrefix(phrase) {
                    best = max(best, 80)
                } else if words.allSatisfy({ word in name.contains { $0.hasPrefix(word) } }) {
                    best = max(best, 60)
                } else if words.allSatisfy({ joined.contains($0) }) {
                    best = max(best, 40)
                }
            }
            return best > 0 ? (food, best) : nil
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.food.name < $1.food.name }
            .prefix(limit)
            .map(\.food)
    }

    /// Lowercased, accent-free words with a trailing plural "s" removed.
    static func normalizedWords(_ text: String) -> [String] {
        Validation.comparisonKey(text)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { word in
                var word = String(word)
                if word.count > 3, word.hasSuffix("s") {
                    word.removeLast()
                }
                return word
            }
    }
}
