import Foundation

/// The parts of a recipe used to compare it with the library.
public struct RecipeFingerprint: Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var ingredientNames: [String]
    public var sourceURL: String?

    public init(id: UUID, title: String, ingredientNames: [String], sourceURL: String?) {
        self.id = id
        self.title = title
        self.ingredientNames = ingredientNames
        self.sourceURL = sourceURL
    }

    public init(id: UUID, content: RecipeContent) {
        self.init(id: id, title: content.title, ingredientNames: content.ingredients.map(\.name), sourceURL: content.source.url)
    }
}

public struct DuplicateCandidate: Hashable, Sendable, Identifiable {
    public enum Reason: String, Hashable, Sendable {
        case sameSource
        case similarTitle
        case similarIngredients

        public var label: String {
            switch self {
            case .sameSource: return "Same source link"
            case .similarTitle: return "Similar name"
            case .similarIngredients: return "Similar ingredients"
            }
        }
    }

    public var id: UUID
    public var title: String
    /// 0…1
    public var score: Double
    public var reasons: [Reason]
}

/// Finds recipes in the library that are probably the same as a new one.
/// It only *reports* candidates; NutiFit never merges recipes automatically.
public enum DuplicateDetector {

    public static let defaultThreshold = 0.6

    private static let titleNoise: Set<String> = [
        "recipe", "receta", "easy", "facil", "quick", "rapido", "rapida", "best", "healthy", "saludable",
        "homemade", "casero", "casera", "simple", "perfect", "perfecto", "perfecta", "my", "mi"
    ]

    public static func candidates(
        for draft: RecipeFingerprint,
        in library: [RecipeFingerprint],
        threshold: Double = defaultThreshold
    ) -> [DuplicateCandidate] {
        let draftSource = SourceLinkClassifier.canonicalSourceKey(draft.sourceURL)
        let draftTitle = Set(TextNormalizer.tokens(draft.title, removing: titleNoise))
        let draftIngredients = ingredientTokens(draft.ingredientNames)

        var result: [DuplicateCandidate] = []
        for existing in library where existing.id != draft.id {
            var reasons: [DuplicateCandidate.Reason] = []
            if let draftSource, draftSource == SourceLinkClassifier.canonicalSourceKey(existing.sourceURL) {
                result.append(DuplicateCandidate(id: existing.id, title: existing.title, score: 1, reasons: [.sameSource]))
                continue
            }
            let titleTokens = Set(TextNormalizer.tokens(existing.title, removing: titleNoise))
            let titleScore = TextNormalizer.jaccard(draftTitle, titleTokens)
            let ingredientTokensExisting = ingredientTokens(existing.ingredientNames)

            let score: Double
            if !draftIngredients.isEmpty && !ingredientTokensExisting.isEmpty {
                let ingredientScore = TextNormalizer.jaccard(draftIngredients, ingredientTokensExisting)
                score = 0.6 * titleScore + 0.4 * ingredientScore
                if ingredientScore >= 0.6 { reasons.append(.similarIngredients) }
            } else {
                score = titleScore
            }
            if titleScore >= 0.6 { reasons.append(.similarTitle) }

            let identicalTitle = !draftTitle.isEmpty && draftTitle == titleTokens
            if score >= threshold || identicalTitle {
                if reasons.isEmpty { reasons.append(.similarTitle) }
                result.append(DuplicateCandidate(id: existing.id, title: existing.title, score: max(score, identicalTitle ? 0.9 : 0), reasons: reasons))
            }
        }
        return result.sorted { $0.score > $1.score }
    }

    private static func ingredientTokens(_ names: [String]) -> Set<String> {
        Set(names.flatMap { TextNormalizer.tokens($0, removing: TextNormalizer.ingredientDescriptors) })
    }
}
