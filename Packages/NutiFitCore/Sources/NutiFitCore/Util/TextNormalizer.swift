import Foundation

/// Text normalisation shared by food matching and duplicate detection.
/// Handles English and Spanish (lowercase, accents removed, simple plural stemming).
public enum TextNormalizer {

    /// Lowercased, accent-free text with punctuation replaced by spaces.
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var result = ""
        result.reserveCapacity(folded.count)
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        if result.hasSuffix(" ") { result.removeLast() }
        return result
    }

    /// Normalised, stemmed tokens with stopwords removed.
    public static func tokens(_ text: String, removing extra: Set<String> = []) -> [String] {
        normalize(text)
            .split(separator: " ")
            .map(String.init)
            .filter { !stopwords.contains($0) && !extra.contains($0) }
            .map(stem)
            .filter { !$0.isEmpty }
    }

    /// Very small, deterministic plural stemmer for English and Spanish.
    /// Both sides of a comparison go through the same function, so consistency
    /// matters more than linguistic accuracy.
    public static func stem(_ word: String) -> String {
        guard word.count > 3, word.rangeOfCharacter(from: .decimalDigits) == nil else { return word }
        if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }        // berries → berry
        if word.hasSuffix("oes") { return String(word.dropLast(2)) }              // tomatoes → tomato
        if word.hasSuffix("es") {
            let beforeEs = word.dropLast(2).last
            // limones → limon, flores → flor, boxes → box, dishes → dish
            if let c = beforeEs, "nrldzxjh".contains(c) { return String(word.dropLast(2)) }
            return String(word.dropLast())                                       // grapes → grape
        }
        if word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us") && !word.hasSuffix("is") {
            return String(word.dropLast())                                       // eggs → egg
        }
        return word
    }

    /// Function words ignored when matching (English + Spanish).
    public static let stopwords: Set<String> = [
        "a", "an", "the", "of", "and", "or", "with", "without", "for", "to", "in", "on", "into",
        "de", "del", "la", "el", "los", "las", "un", "una", "unos", "unas", "y", "o", "con", "sin",
        "para", "en", "al", "a"
    ]

    /// Preparation and size descriptors that should not affect food matching.
    public static let ingredientDescriptors: Set<String> = [
        "fresh", "freshly", "chopped", "diced", "sliced", "minced", "grated", "shredded", "crushed",
        "peeled", "large", "medium", "small", "big", "whole", "boneless", "organic", "finely", "roughly",
        "thinly", "cubed", "halved", "quartered", "ripe", "optional", "about", "approx", "approximately",
        "picado", "picada", "troceado", "troceada", "rallado", "rallada", "pelado", "pelada", "grande",
        "grandes", "mediano", "mediana", "pequeno", "pequena", "fresco", "fresca", "maduro", "madura",
        "cortado", "cortada", "laminado", "laminada", "opcional", "aproximadamente", "unos", "trozo", "trozos"
    ].reduce(into: Set<String>()) { $0.insert(stem($1)); $0.insert($1) }

    /// Jaccard similarity of two token sets (0…1).
    public static func jaccard<T: Hashable>(_ a: Set<T>, _ b: Set<T>) -> Double {
        if a.isEmpty && b.isEmpty { return 0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        return union == 0 ? 0 : Double(intersection) / Double(union)
    }
}
