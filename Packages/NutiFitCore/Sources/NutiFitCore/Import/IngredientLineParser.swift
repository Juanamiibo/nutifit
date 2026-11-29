import Foundation

/// Parses a single ingredient line ("1 1/2 cups flour", "200 g de harina",
/// "2 eggs", "Salt to taste") into quantity, unit and name.
///
/// The parser never invents amounts: ranges ("1–2 tbsp") and "to taste" lines
/// get `quantity == nil` and an explanatory note, so the user decides.
public enum IngredientLineParser {

    public static func parse(_ line: String) -> RecipeIngredient {
        let original = line.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = stripBullet(original)
        var notes: [String] = []

        // "(optional)" keeps the amount; it is only noted.
        if let range = text.range(of: #"\(?\b(optional|opcional)\b\)?"#, options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
            notes.append("Optional")
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–"))
        }

        // "to taste", "al gusto"… → no quantity unless one is written.
        if let range = toTasteRange(in: text) {
            text.removeSubrange(range)
            notes.append("To taste")
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–"))
        }

        var cursor = TextCursor(text)
        var quantity: Double?
        var unit: MeasurementUnit?
        var unrecognizedUnit: String?

        if let first = cursor.readNumber() {
            quantity = first
            cursor.skipSpaces()
            // Range: "1-2", "1 – 2", "1 to 2", "1 a 2".
            let save = cursor.position
            if cursor.consume(anyOf: ["-", "–", "—"]) || cursor.consumeWord(anyOf: ["to", "a", "o", "or"]) {
                cursor.skipSpaces()
                if let second = cursor.readNumber() {
                    notes.append("Range \(NumberFormatting.quantity(first))–\(NumberFormatting.quantity(second)) in source")
                    quantity = nil
                } else {
                    cursor.position = save
                }
            }
            cursor.skipSpaces()

            // Multiplier: "2 x 150 g salmon".
            let multSave = cursor.position
            if cursor.consumeWord(anyOf: ["x", "×"]) || cursor.consume(anyOf: ["×"]) {
                cursor.skipSpaces()
                if let inner = cursor.readNumber() {
                    quantity = quantity.map { $0 * inner }
                    cursor.skipSpaces()
                } else {
                    cursor.position = multSave
                }
            }

            // Parenthetical size: "1 (400 g) can tomatoes" → 400 g.
            if cursor.peek() == "(" {
                let parenSave = cursor.position
                cursor.advance()
                cursor.skipSpaces()
                if let inner = cursor.readNumber() {
                    cursor.skipSpaces()
                    let word = cursor.readWord()
                    if let innerUnit = MeasurementUnit.parse(word), innerUnit.dimension != .count {
                        cursor.skipSpaces()
                        if cursor.peek() == ")" {
                            cursor.advance()
                            quantity = quantity.map { $0 * inner }
                            unit = innerUnit
                            cursor.skipSpaces()
                            // Skip container word: "can", "tin", "jar", "lata", "bote"…
                            let containerSave = cursor.position
                            let container = cursor.readWord().lowercased()
                            if !containers.contains(container) { cursor.position = containerSave }
                        } else {
                            cursor.position = parenSave
                        }
                    } else {
                        cursor.position = parenSave
                    }
                } else {
                    cursor.position = parenSave
                }
            }

            if unit == nil {
                let unitSave = cursor.position
                let word = cursor.readWord()
                if let parsed = MeasurementUnit.parse(word) {
                    unit = parsed
                    // "of" / "de" after a unit: "2 cups of flour", "200 g de harina".
                    cursor.skipSpaces()
                    let ofSave = cursor.position
                    if !cursor.consumeWord(anyOf: ["of", "de", "del", "d"]) { cursor.position = ofSave }
                } else if !word.isEmpty, isLikelyUnitAbbreviation(word) {
                    unrecognizedUnit = word
                } else {
                    cursor.position = unitSave
                    // "2 eggs": a number followed directly by a food is a count.
                    unit = .piece
                }
            }
        } else if let parsedUnit = leadingUnitWithoutNumber(&cursor) {
            // "pinch of salt", "una pizca de sal" → unit known, quantity 1 only if explicit article.
            unit = parsedUnit.unit
            quantity = parsedUnit.impliedOne ? 1 : nil
        }

        cursor.skipSpaces()
        var name = cursor.remainder.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–"))
        // Keep preparation notes after a comma out of the name: "chicken breast, diced".
        if let comma = name.firstIndex(of: ",") {
            let note = name[name.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !note.isEmpty { notes.append(note) }
            name = String(name[..<comma]).trimmingCharacters(in: .whitespaces)
        }
        if name.isEmpty { name = original }

        return RecipeIngredient(
            originalText: original,
            name: capitalizeFirst(name),
            quantity: quantity,
            unit: quantity == nil && unit == .piece ? nil : unit,
            unrecognizedUnit: unrecognizedUnit,
            note: notes.isEmpty ? nil : notes.joined(separator: " · ")
        )
    }

    /// Whether a line looks like an ingredient (used when there is no "Ingredients" heading).
    public static func looksLikeIngredient(_ line: String) -> Bool {
        let text = stripBullet(line)
        guard !text.isEmpty, text.count <= 120 else { return false }
        var TextCursor = TextCursor(text)
        if TextCursor.readNumber() != nil {
            TextCursor.skipSpaces()
            let word = TextCursor.readWord()
            // "1. Preheat the oven" is a step, not an ingredient.
            if text.range(of: #"^\d+\s*[\.\)]\s"#, options: .regularExpression) != nil { return false }
            if MeasurementUnit.parse(word) != nil { return true }
            return text.split(separator: " ").count <= 8
        }
        return toTasteRange(in: text) != nil
    }

    // MARK: - Helpers

    static let containers: Set<String> = ["can", "cans", "tin", "tins", "jar", "jars", "pack", "packs", "package", "packages",
                                          "lata", "latas", "bote", "botes", "paquete", "paquetes", "tarro", "tarros", "brick"]

    static func stripBullet(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let bulletScalars = CharacterSet(charactersIn: "-•*·▪▫◦‣⁃–—▢☐✓✔︎➤►>~")
        while let first = text.unicodeScalars.first,
              bulletScalars.contains(first) || first.properties.isEmojiPresentation || (first.properties.isEmoji && first.value > 0x2000) {
            text.unicodeScalars.removeFirst()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    static func toTasteRange(in text: String) -> Range<String.Index>? {
        let patterns = [
            #"\bto taste\b"#, #"\bas needed\b"#, #"\bas required\b"#, #"\bal gusto\b"#, #"\ba gusto\b"#,
            #"\bc/n\b"#, #"\bcantidad necesaria\b"#
        ]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                return range
            }
        }
        return nil
    }

    private static func isLikelyUnitAbbreviation(_ word: String) -> Bool {
        // Short tokens with a trailing dot, e.g. "cs." are probably units we don't know.
        word.hasSuffix(".") && word.count <= 5
    }

    private static func leadingUnitWithoutNumber(_ cursor: inout TextCursor) -> (unit: MeasurementUnit, impliedOne: Bool)? {
        let save = cursor.position
        var impliedOne = false
        let first = cursor.readWord().lowercased()
        var unitWord = first
        if ["a", "an", "one", "un", "una", "uno"].contains(first) {
            impliedOne = true
            cursor.skipSpaces()
            unitWord = cursor.readWord()
        }
        guard let unit = MeasurementUnit.parse(unitWord) else {
            cursor.position = save
            return nil
        }
        cursor.skipSpaces()
        let ofSave = cursor.position
        if !cursor.consumeWord(anyOf: ["of", "de", "del"]) { cursor.position = ofSave }
        return (unit, impliedOne)
    }

    private static func capitalizeFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    // MARK: - Minimal TextCursor over Characters

    struct TextCursor {
        let characters: [Character]
        var position: Int = 0

        init(_ text: String) { characters = Array(text) }

        var isAtEnd: Bool { position >= characters.count }
        var remainder: String { isAtEnd ? "" : String(characters[position...]) }

        func peek() -> Character? { isAtEnd ? nil : characters[position] }
        mutating func advance() { position += 1 }

        mutating func skipSpaces() {
            while let c = peek(), c.isWhitespace { advance() }
        }

        mutating func consume(anyOf options: [Character]) -> Bool {
            if let c = peek(), options.contains(c) { advance(); return true }
            return false
        }

        /// Consumes a whole word (followed by a space/end) if it is one of `options` (case-insensitive).
        mutating func consumeWord(anyOf options: [String]) -> Bool {
            let save = position
            let word = readWord().lowercased()
            if options.contains(word) { return true }
            position = save
            return false
        }

        /// Reads letters (and a trailing dot) up to whitespace, digit or punctuation.
        mutating func readWord() -> String {
            var word = ""
            while let c = peek(), !c.isWhitespace, c != ",", c != "(", c != ")", c != ";", c != ":" {
                if c.isNumber && !word.isEmpty { break }
                if c.isNumber { break }
                word.append(c)
                advance()
            }
            return word
        }

        /// Reads "2", "1.5", "0,5", "1/2", "1 1/2", "½", "1½", "1-½".
        mutating func readNumber() -> Double? {
            let start = position
            guard let whole = readSimpleNumber() else {
                if let fraction = readUnicodeFraction() { return fraction }
                position = start
                return nil
            }
            // Unicode fraction directly after: "1½".
            if let fraction = readUnicodeFraction() { return whole + fraction }
            // "1/2"
            if peek() == "/" || peek() == "⁄" {
                let save = position
                advance()
                if let denominator = readSimpleNumber(), denominator > 0 {
                    return whole / denominator
                }
                position = save
            }
            // Mixed number: "1 1/2" or "1 ½".
            let save = position
            if peek() == " " {
                skipSpaces()
                if let fraction = readUnicodeFraction() { return whole + fraction }
                let fracStart = position
                if let numerator = readSimpleNumber(), peek() == "/" || peek() == "⁄" {
                    advance()
                    if let denominator = readSimpleNumber(), denominator > 0, numerator < denominator {
                        return whole + numerator / denominator
                    }
                }
                position = fracStart
                position = save
            }
            return whole
        }

        private mutating func readSimpleNumber() -> Double? {
            var digits = ""
            var seenSeparator = false
            while let c = peek() {
                if c.isASCII && c.isNumber {
                    digits.append(c)
                    advance()
                } else if (c == "." || c == ","), !seenSeparator, !digits.isEmpty,
                          position + 1 < characters.count, characters[position + 1].isASCII, characters[position + 1].isNumber {
                    // "0,5" or "1.5" (but not "1." at the end of a step number).
                    digits.append(".")
                    seenSeparator = true
                    advance()
                } else {
                    break
                }
            }
            return digits.isEmpty ? nil : Double(digits)
        }

        private mutating func readUnicodeFraction() -> Double? {
            guard let c = peek(), let value = TextCursor.unicodeFractions[c] else { return nil }
            advance()
            return value
        }

        static let unicodeFractions: [Character: Double] = [
            "½": 0.5, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 0.25, "¾": 0.75,
            "⅕": 0.2, "⅖": 0.4, "⅗": 0.6, "⅘": 0.8, "⅙": 1.0 / 6, "⅚": 5.0 / 6,
            "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875
        ]
    }
}
