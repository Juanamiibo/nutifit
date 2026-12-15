import Foundation

/// A planned recipe, as the shopping list needs it.
public struct PlannedRecipe: Hashable, Sendable {
    public var title: String
    /// Servings that will be cooked (0 = leftovers, nothing to buy).
    public var plannedServings: Int
    /// Servings the recipe's ingredients are written for.
    public var recipeServings: Int
    public var ingredients: [IngredientLine]

    public init(title: String, plannedServings: Int, recipeServings: Int, ingredients: [IngredientLine]) {
        self.title = title
        self.plannedServings = plannedServings
        self.recipeServings = recipeServings
        self.ingredients = ingredients
    }
}

/// One thing to buy: an ingredient with its amounts added up over the whole plan.
public struct ShoppingItem: Hashable, Sendable, Identifiable {
    /// Normalised name; identifies the item when the list is rebuilt.
    public let key: String
    public let name: String
    /// "450 g", "450 g + 1 cup", or empty when no recipe gives a quantity.
    public let amountText: String
    /// Titles of the recipes that use it, in plan order.
    public let recipes: [String]

    public var id: String { key }

    public init(key: String, name: String, amountText: String, recipes: [String]) {
        self.key = key
        self.name = name
        self.amountText = amountText
        self.recipes = recipes
    }
}

/// The ingredients needed for a plan.
///
/// Amounts of the same ingredient are added only when the units allow it exactly:
/// g with kg, ml with l, tsp with tbsp. Anything else is shown side by side
/// ("200 g + 1 cup"), never converted with a guess.
public struct ShoppingList: Hashable, Sendable {
    /// Alphabetical.
    public let items: [ShoppingItem]

    public init(recipes: [PlannedRecipe]) {
        var entries: [String: Entry] = [:]
        for recipe in recipes where recipe.plannedServings > 0 {
            let factor = Double(recipe.plannedServings) / Double(max(recipe.recipeServings, 1))
            for written in recipe.ingredients {
                let line = ShoppingList.withUnit(written)
                let name = ShoppingList.shoppingName(line.name)
                let key = ShoppingList.key(for: name)
                var entry = entries[key] ?? Entry(name: name)
                if let quantity = line.quantity {
                    let (measure, amount) = Measure.of(quantity: quantity * factor, unit: line.unit)
                    entry.amounts[measure, default: 0] += amount
                } else {
                    entry.hasUnquantified = true
                }
                if !entry.recipes.contains(recipe.title) {
                    entry.recipes.append(recipe.title)
                }
                entries[key] = entry
            }
        }
        items = entries
            .map { key, entry in
                ShoppingItem(key: key, name: entry.name, amountText: entry.amountText, recipes: entry.recipes)
            }
            .sorted { ($0.key, $0.name) < ($1.key, $1.name) }
    }

    /// Plain text to send or paste elsewhere: "- Chicken breast: 1.3 kg".
    public static func text(title: String, items: [ShoppingItem]) -> String {
        ([title] + items.map { $0.amountText.isEmpty ? "- \($0.name)" : "- \($0.name): \($0.amountText)" })
            .joined(separator: "\n")
    }

    // MARK: Amounts

    private struct Entry {
        var name: String
        var amounts: [Measure: Double] = [:]
        var hasUnquantified = false
        var recipes: [String] = []

        var amountText: String {
            var parts = amounts
                .sorted { ($0.key.order, $0.key.unit) < ($1.key.order, $1.key.unit) }
                .map { $0.key.format($0.value) }
            if hasUnquantified, !parts.isEmpty {
                parts.append("extra")
            }
            return parts.joined(separator: " + ")
        }
    }

    /// Recipes saved before a unit spelling was known keep it in the name ("1" +
    /// "cda de mostaza"): read the line again to find the unit.
    private static func withUnit(_ line: IngredientLine) -> IngredientLine {
        guard line.quantity != nil, line.unit == nil,
              let parsed = IngredientLineParser.parse(line.text), parsed.unit != nil else { return line }
        return IngredientLine(quantity: line.quantity, unit: parsed.unit, name: parsed.name)
    }

    /// Units that can be added together.
    private enum Measure: Hashable {
        case grams
        case milliliters
        case teaspoons
        /// "2 eggs".
        case count
        /// Cups, pinches, cans... each on its own.
        case other(String)

        static func of(quantity: Double, unit: String?) -> (Measure, Double) {
            switch unit {
            case nil, "piece": (.count, quantity)
            case "mg": (.grams, quantity / 1000)
            case "g": (.grams, quantity)
            case "kg": (.grams, quantity * 1000)
            case "ml": (.milliliters, quantity)
            case "cl": (.milliliters, quantity * 10)
            case "dl": (.milliliters, quantity * 100)
            case "l": (.milliliters, quantity * 1000)
            case "tsp": (.teaspoons, quantity)
            case "tbsp": (.teaspoons, quantity * 3)
            case let unit?: (.other(unit), quantity)
            }
        }

        var order: Int {
            switch self {
            case .grams: 0
            case .milliliters: 1
            case .count: 2
            case .other: 3
            case .teaspoons: 4
            }
        }

        var unit: String {
            if case .other(let unit) = self { return unit }
            return ""
        }

        func format(_ amount: Double) -> String {
            switch self {
            case .grams: Measure.metric(amount, small: "g", large: "kg")
            case .milliliters: Measure.metric(amount, small: "ml", large: "l")
            case .teaspoons:
                amount >= 3 - 1e-9 ? "\(Measure.kitchen(amount / 3)) tbsp" : "\(Measure.kitchen(amount)) tsp"
            case .count: Measure.kitchen(amount)
            case .other(let unit): "\(Measure.kitchen(amount)) \(unit)"
            }
        }

        /// Quarters and thirds as they are; anything else with one decimal (2.833 -> 2.8).
        private static func kitchen(_ amount: Double) -> String {
            let isSimple = [4.0, 3.0].contains { abs(amount * $0 - (amount * $0).rounded()) < 1e-6 }
            return IngredientLineParser.format(isSimple ? amount : max((amount * 10).rounded() / 10, 0.1))
        }

        /// Precise enough to shop: whole grams, one decimal below 10 g, kg from 1000 g.
        private static func metric(_ amount: Double, small: String, large: String) -> String {
            if amount >= 999.5 {
                return "\(IngredientLineParser.format((amount / 10).rounded() / 100)) \(large)"
            }
            let rounded = amount >= 10 ? amount.rounded() : max((amount * 10).rounded() / 10, 0.1)
            return "\(IngredientLineParser.format(rounded)) \(small)"
        }
    }

    // MARK: Names

    /// What to buy, without how it is prepared: "chicken breast (2 lb), cut into
    /// strips" -> "Chicken breast". Text after a comma is dropped only when it
    /// starts like a preparation note, so "salt, pepper" loses nothing.
    static func shoppingName(_ name: String) -> String {
        var depth = 0
        var text = ""
        for character in name {
            if character == "(" {
                depth += 1
            } else if character == ")", depth > 0 {
                depth -= 1
            } else if depth == 0 {
                text.append(character)
            }
        }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: " ,", with: ",").replacingOccurrences(of: " :", with: ":")

        let parts = text.components(separatedBy: ",")
        if let cut = parts.indices.dropFirst().first(where: { isPreparationNote(parts[$0]) }) {
            text = parts[..<cut].joined(separator: ",")
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
        for suffix in [" to taste", " al gusto"] where text.lowercased().hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
        }
        for prefix in ["diced ", "boneless ", "skinless "] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        guard let first = text.first else {
            return name
        }
        return first.uppercased() + text.dropFirst()
    }

    private static func isPreparationNote(_ text: String) -> Bool {
        guard let word = Validation.comparisonKey(text).split(whereSeparator: { !$0.isLetter }).first.map(String.init) else {
            return true  // nothing after the comma
        }
        return preparationWords.contains(word) || preparationStems.contains { word.hasPrefix($0) }
    }

    private static let preparationWords: Set<String> = [
        "a", "as", "for", "to", "cut", "chopped", "diced", "sliced", "grated", "minced", "shredded", "crushed", "mashed",
        "finely", "thinly", "freshly", "roughly", "coarsely", "beaten", "melted", "softened", "cooled", "quartered",
        "halved", "boiled", "drained", "rinsed", "washed", "trimmed", "peeled", "seeds", "seeded", "defrosted", "divided", "optional",
        "al", "en", "para", "finamente", "opcional"
    ]

    /// Spanish participles in any gender and number: picado, picada, picados...
    private static let preparationStems = [
        "picad", "cortad", "trocead", "rallad", "pelad", "laminad", "triturad", "fundid", "derretid", "batid", "lavad", "escurrid"
    ]

    /// Same key for singular and plural, with or without accents and capitals, and
    /// for "salt and pepper", "salt & pepper" and "salt + pepper".
    static func key(for name: String) -> String {
        Validation.comparisonKey(name)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "%" })
            .map(String.init)
            .filter { !["and", "y"].contains($0) }
            .map { singular($0).replacingOccurrences(of: "yoghurt", with: "yogurt") }
            .joined(separator: " ")
    }

    private static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        return String(word.dropLast(word.hasSuffix("oes") ? 2 : 1))
    }
}
