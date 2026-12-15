import Foundation

/// One ingredient of a recipe: an optional quantity and unit, and a name.
///
/// Phase 2 keeps ingredients as structured text. Phase 3 links each one to a food
/// with nutrition data.
public struct IngredientLine: Hashable, Sendable, Codable {
    public var quantity: Double?
    /// Canonical unit symbol (for example "g", "ml", "tbsp"), or nil.
    public var unit: String?
    public var name: String

    public init(quantity: Double? = nil, unit: String? = nil, name: String) {
        self.quantity = quantity
        self.unit = unit
        self.name = name
    }

    /// The line as the user would write it, for example "200 g chickpeas".
    public var text: String {
        var parts: [String] = []
        if let quantity {
            parts.append(IngredientLineParser.format(quantity))
        }
        if let unit {
            parts.append(unit)
        }
        parts.append(name)
        return parts.joined(separator: " ")
    }
}

/// Turns free text ("200 g chickpeas", "1/2 tsp salt", "2 eggs") into `IngredientLine`s.
///
/// Only a leading number and a known unit are interpreted; everything else is kept
/// as the name, so nothing the user typed is lost.
public enum IngredientLineParser {
    /// Accepted spellings (English and Spanish, compared without case or accents)
    /// mapped to the canonical unit symbol.
    static let unitAliases: [String: String] = {
        var aliases: [String: String] = [:]
        let groups: [String: [String]] = [
            "g": ["g", "gr", "grs", "gram", "grams", "gramo", "gramos"],
            "kg": ["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms", "kilogramo", "kilogramos"],
            "mg": ["mg"],
            "ml": ["ml", "milliliter", "milliliters", "millilitre", "millilitres", "mililitro", "mililitros"],
            "cl": ["cl"],
            "dl": ["dl"],
            "l": ["l", "liter", "liters", "litre", "litres", "litro", "litros"],
            "tsp": ["tsp", "teaspoon", "teaspoons", "cucharadita", "cucharaditas", "cdta", "cdtas", "cdita", "cditas"],
            "tbsp": ["tbsp", "tablespoon", "tablespoons", "cucharada", "cucharadas", "cda", "cdas"],
            "cup": ["cup", "cups", "taza", "tazas"],
            "pinch": ["pinch", "pinches", "pizca", "pizcas"],
            "clove": ["clove", "cloves", "diente", "dientes"],
            "slice": ["slice", "slices", "rebanada", "rebanadas", "loncha", "lonchas"],
            "can": ["can", "cans", "lata", "latas"],
            "piece": ["piece", "pieces", "pc", "pcs", "unit", "units", "unidad", "unidades", "ud", "uds"],
            "serving": ["serving", "servings", "racion", "raciones"]
        ]
        for (canonical, spellings) in groups {
            for spelling in spellings {
                aliases[spelling] = canonical
            }
        }
        return aliases
    }()

    private static let vulgarFractions: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3.0, "⅔": 2.0 / 3.0, "⅛": 0.125
    ]

    /// Connector words dropped between the unit and the name ("200 g of rice").
    private static let connectors: Set<String> = ["of", "de"]

    /// Parses every non-empty line. Leading bullets ("-", "•", "*") are ignored.
    public static func parseList(_ text: String) -> [IngredientLine] {
        text.split(whereSeparator: \.isNewline).compactMap { parse(String($0)) }
    }

    /// The lines as text, one per line (inverse of `parseList`).
    public static func format(_ lines: [IngredientLine]) -> String {
        lines.map(\.text).joined(separator: "\n")
    }

    /// Parses one line; nil if it is empty.
    public static func parse(_ raw: String) -> IngredientLine? {
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = line.first, "-•*·".contains(first) {
            line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        guard !line.isEmpty else {
            return nil
        }

        var tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        var quantity: Double?
        var unit: String?

        // Quantity: "200", "1.5", "1,5", "1/2", "½", "1½", "1 1/2", or attached "200g".
        if let value = number(from: tokens[0]) {
            quantity = value
            tokens.removeFirst()
            if let next = tokens.first, next.contains("/") || next.count == 1, let fraction = number(from: next), fraction < 1 {
                quantity = value + fraction
                tokens.removeFirst()
            }
        } else if let (value, attachedUnit) = numberWithAttachedUnit(tokens[0]) {
            quantity = value
            unit = attachedUnit
            tokens.removeFirst()
        }

        // Unit: only directly after a quantity, and only if a name follows.
        if quantity != nil, unit == nil, tokens.count > 1, let canonical = unitAliases[Validation.comparisonKey(tokens[0])] {
            unit = canonical
            tokens.removeFirst()
        }

        if unit != nil, tokens.count > 1, connectors.contains(Validation.comparisonKey(tokens[0])) {
            tokens.removeFirst()
        }

        let name = tokens.joined(separator: " ")
        guard !name.isEmpty else {
            // Only a number: keep the original text as the name rather than lose it.
            return IngredientLine(name: line)
        }
        return IngredientLine(quantity: quantity, unit: unit, name: name)
    }

    /// Shortest readable form that parses back to the same value: 200, 1.5,
    /// 1/3, 1 2/3 (thirds as fractions, since they have no exact decimal form).
    public static func format(_ quantity: Double) -> String {
        if quantity == quantity.rounded(), abs(quantity) < 1e9 {
            return String(Int(quantity))
        }
        let thirds = quantity * 3
        if quantity > 0, quantity < 1e6, abs(thirds - thirds.rounded()) < 1e-9 {
            let whole = Int(quantity)
            let remainder = Int(thirds.rounded()) - whole * 3
            let fraction = "\(remainder)/3"
            return whole == 0 ? fraction : "\(whole) \(fraction)"
        }
        var text = String(format: "%.3f", quantity)
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    /// A positive number written as an integer, decimal (dot or comma), simple
    /// fraction or vulgar fraction, optionally preceded by an integer ("1½").
    static func number(from token: String) -> Double? {
        if let last = token.last, let fraction = vulgarFractions[last] {
            let whole = token.dropLast()
            if whole.isEmpty {
                return fraction
            }
            guard let wholeValue = Int(whole), wholeValue >= 0 else {
                return nil
            }
            return Double(wholeValue) + fraction
        }
        if token.contains("/") {
            let parts = token.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let numerator = Int(parts[0]), let denominator = Int(parts[1]),
                  numerator > 0, denominator > 0 else {
                return nil
            }
            return Double(numerator) / Double(denominator)
        }
        guard token.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }),
              token.first?.isNumber == true,
              let value = Double(token.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    /// "200g" or "1.5kg": a number immediately followed by a known unit.
    private static func numberWithAttachedUnit(_ token: String) -> (Double, String)? {
        guard let split = token.firstIndex(where: { !($0.isASCII && ($0.isNumber || $0 == "." || $0 == ",")) }),
              split != token.startIndex else {
            return nil
        }
        guard let value = number(from: String(token[..<split])),
              let unit = unitAliases[Validation.comparisonKey(String(token[split...]))] else {
            return nil
        }
        return (value, unit)
    }
}
