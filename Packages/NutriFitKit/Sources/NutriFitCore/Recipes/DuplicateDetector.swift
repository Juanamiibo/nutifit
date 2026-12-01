/// Finds recipes that may be the same as another one.
///
/// It only *flags* possible duplicates; the user always decides. Rules:
/// - Same title, ignoring case, accents and spacing.
/// - Similar titles (shared significant words) and, when both have ingredients,
///   mostly the same ingredients.
public enum DuplicateDetector {
    /// Share of title words required when ingredients can be compared too.
    static let titleThresholdWithIngredients = 0.5
    /// Share of ingredients required alongside a similar title.
    static let ingredientThreshold = 0.6
    /// Share of title words required when ingredients cannot be compared.
    static let titleThresholdAlone = 0.6

    private static let stopWords: Set<String> = [
        "and", "with", "the", "for", "con", "del", "los", "las", "una", "para"
    ]

    public static func possibleDuplicates(of candidate: RecipeFacts, in library: [RecipeFacts]) -> [RecipeFacts] {
        library.filter { $0.id != candidate.id && isPossibleDuplicate(candidate, $0) }
    }

    public static func isPossibleDuplicate(_ a: RecipeFacts, _ b: RecipeFacts) -> Bool {
        let titleA = Validation.comparisonKey(a.title)
        let titleB = Validation.comparisonKey(b.title)
        if !titleA.isEmpty, titleA == titleB {
            return true
        }

        let titleSimilarity = jaccard(words(in: a.title), words(in: b.title))
        let ingredientsA = Set(a.ingredientNames.map(Validation.comparisonKey))
        let ingredientsB = Set(b.ingredientNames.map(Validation.comparisonKey))

        if ingredientsA.count >= 2, ingredientsB.count >= 2 {
            return titleSimilarity >= titleThresholdWithIngredients
                && jaccard(ingredientsA, ingredientsB) >= ingredientThreshold
        }
        return titleSimilarity >= titleThresholdAlone
    }

    /// Significant words: at least 3 letters, not a stop word.
    static func words(in text: String) -> Set<String> {
        let key = Validation.comparisonKey(text)
        let words = key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return Set(words.filter { $0.count >= 3 && !stopWords.contains($0) })
    }

    static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        let union = a.union(b)
        guard !union.isEmpty else {
            return 0
        }
        return Double(a.intersection(b).count) / Double(union.count)
    }
}
