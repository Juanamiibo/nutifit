import Foundation

/// A recipe read from text, ready for the user to review before saving.
public struct ImportedRecipe: Hashable, Sendable {
    public var draft: RecipeDraft
    /// Fields that could not be found and need the user's attention.
    public var missing: [String]
}

/// Reads a recipe from pasted text (a web page, an Instagram or TikTok caption, a
/// YouTube description, a message...). It recognises Spanish and English section
/// headings, quantities, servings, time and nutrition when they are written out.
///
/// It never invents data: whatever it cannot find is reported in `missing`, and
/// the user reviews and corrects everything before saving.
public enum RecipeTextImporter {
    private static let ingredientHeadings = [
        "ingredients", "ingredientes", "ingredient list", "lista de ingredientes", "lo que necesitas", "full recipe",
        "what you need", "what you'll need", "what you’ll need", "you will need", "you'll need", "you’ll need"
    ]
    private static let stepHeadings = [
        "instructions", "directions", "method", "preparation", "steps",
        "preparacion", "elaboracion", "pasos", "modo de preparacion", "instrucciones", "procedimiento",
        "como se hace", "como hacerlo", "como hacerla", "paso a paso", "how to make it", "how to make",
        "how to cook it", "how to cook", "how to prepare", "step by step", "cooking instructions"
    ]
    private static let nutritionHeadings = [
        "informacion nutricional", "valores nutricionales", "valor nutricional", "nutrition facts",
        "nutrition information", "nutrition", "nutricion", "macros"
    ]
    /// Page text that is not part of the recipe (Cookidoo, blogs).
    private static let ignoredLines: Set<String> = [
        "dificultad", "facil", "media", "medio", "dificil", "imprimir", "compartir", "difficulty", "easy", "medium"
    ]
    /// A line that is only one of these labels takes its value from the next line
    /// (Cookidoo writes "Raciones" / "4 raciones", "Calorías" / "1938 kJ / 463 kcal").
    private static let valueLabels: Set<String> = [
        "raciones", "porciones", "comensales", "servings", "serves", "tiempo de preparacion", "tiempo de coccion",
        "tiempo total", "tiempo", "preparation time", "prep time", "cook time", "cooking time", "total time",
        "calorias", "calories", "energia", "energy", "kcal", "proteinas", "proteina", "protein",
        "hidratos de carbono", "carbohidratos", "hidratos", "carbohydrates", "carbs", "grasas", "grasa", "fat"
    ]

    public static func parse(_ text: String) -> ImportedRecipe {
        let lines = mergingValueLines(
            text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )

        var title = ""
        var summary: [String] = []
        var notes: [String] = []
        var ingredients: [IngredientLine] = []
        var steps: [String] = []
        var servings: Int?
        var minutes: Int?
        var source = ""
        var kcal: Double?, protein: Double?, carbs: Double?, fat: Double?
        enum Mode { case unknown, ingredients, steps, nutrition }
        var mode = Mode.unknown
        let hasHeadings = lines.enumerated().contains { index, line in
            let key = Validation.comparisonKey(line).trimmingCharacters(in: CharacterSet(charactersIn: ":#* "))
            return isHeading(key, ingredientHeadings, allowDigits: true) || isHeading(key, stepHeadings, allowDigits: false)
                || ((index > 0 || line.hasSuffix(":"))
                    && isSectionHeading(line, following: Array(lines[(index + 1)..<min(index + 4, lines.count)])))
        }

        for (index, raw) in lines.enumerated() {
            var line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#*").union(.whitespaces))
            let key = Validation.comparisonKey(line).trimmingCharacters(in: CharacterSet(charactersIn: ":"))

            if isHeading(key, ingredientHeadings, allowDigits: true) {
                mode = .ingredients
                servings = servings ?? servingsValue(in: key)  // "Ingredients (1 bowl)", "Full Recipe (Makes 1 Bowl)"
                continue
            }
            if isHeading(key, stepHeadings, allowDigits: false) { mode = .steps; continue }
            // "Macros per serving (half the nuggets + half the dip):" may be long.
            if isHeading(key, nutritionHeadings, allowDigits: true)
                || (line.hasSuffix(":") && isHeading(key, nutritionHeadings, allowDigits: true, maxLength: 90)) {
                mode = .nutrition
                servings = servings ?? servingsValue(in: key)  // "Macros (per bowl — 1 serving)"
                continue
            }
            if ignoredLines.contains(key) { continue }
            // A named ingredient section: "NUGGETS (makes about 23, serves 2):", "Para la masa:".
            if mode == .unknown || mode == .ingredients, !title.isEmpty || line.hasSuffix(":"),
               isSectionHeading(line, following: Array(lines[(index + 1)..<min(index + 4, lines.count)])) {
                mode = .ingredients
                servings = servings ?? servingsValue(in: key)
                continue
            }

            if source.isEmpty, let url = firstURL(in: line) {
                source = url
                if line == url { continue }
            }

            // "330 calories. 50g protein. Done in 5 minutes.": a description, not
            // the title; only its time and servings are read.
            if mode == .unknown, title.isEmpty, sentenceCount(key) >= 2 {
                // "Giant Protein Reese’s — The best sweet recipe…" starts with the name.
                if let (name, rest) = nameAndRest(line) {
                    title = String(name.prefix(RecipeRules.maximumTitleLength))
                    summary.append(rest)
                } else {
                    summary.append(line)
                }
                servings = servings ?? servingsValue(in: key)
                minutes = minutes ?? minutesValue(in: key)
                continue
            }

            if mode == .ingredients, startsAsNumberedStep(line), line.count > 40 {
                mode = .steps  // numbered steps right after the ingredients, without a heading
            }

            if mode == .ingredients {
                line = quantityFirst(line)  // "Greek yogurt — ⅓ cup / 60g" -> "60g Greek yogurt (⅓ cup)"
            }

            // Metadata lines: servings, time and nutrition. An ingredient with a
            // quantity ("30 g protein powder") is never read as nutrition.
            if mode == .ingredients, IngredientLineParser.parse(line)?.quantity != nil {
                if let parsed = IngredientLineParser.parse(line) { ingredients.append(parsed) }
                continue
            }
            // In the steps, "Cocina 40 minutos" is a step, not the recipe's time.
            let lineServings = mode != .steps ? servingsValue(in: key) : nil
            let lineMinutes = mode != .steps ? minutesValue(in: key) : nil
            let lineKcal = number(after: ["kcal", "calorias", "calories", "energia", "energy"], in: key, unitBefore: "kcal")
            let lineProtein = number(after: ["proteinas", "proteina", "protein"], in: key)
            let lineCarbs = number(after: ["hidratos de carbono", "carbohidratos", "hidratos", "carbohydrates", "carbs"], in: key)
            let lineFat = key.contains("satur") ? nil : number(after: ["grasas", "grasa", "fat", "fats"], in: key)
            let nutrientCount = [lineKcal, lineProtein, lineCarbs, lineFat].compactMap { $0 }.count
            // "Per serving: 380 kcal · Protein 30 g", not "Add 30 g protein powder".
            let isNutritionLine = nutrientCount > 0 && (mode == .nutrition || key.contains("kcal") || nutrientCount >= 2
                || nutrientLabelWords.contains(where: { key.hasPrefix($0) }))
            func takeNutrients() {
                kcal = kcal ?? lineKcal
                protein = protein ?? lineProtein
                carbs = carbs ?? lineCarbs
                fat = fat ?? lineFat
            }

            if mode == .nutrition {
                takeNutrients()
                // A tip after the macros ("They keep 3-4 days in the fridge") goes to the
                // notes; the rest of the section (fibre, sugars...) is not steps.
                if nutrientCount == 0, line.split(separator: " ").count >= 6 { notes.append(line) }
                continue
            }
            // A line is metadata only if it says little else ("Para 4 personas · 45 min");
            // a title or a step that mentions a time stays what it is.
            if lineServings != nil || lineMinutes != nil || isNutritionLine, line.count <= 120, isMostlyMetadata(key) {
                servings = servings ?? lineServings
                minutes = minutes ?? lineMinutes
                if isNutritionLine { takeNutrients() }
                continue
            }

            if title.isEmpty && mode == .unknown {
                title = String(line.prefix(RecipeRules.maximumTitleLength))
                // "…chicken nuggets made in 15 minutes": a labelled time in the title counts.
                if timeLabels.contains(where: { key.contains($0) }) { minutes = minutes ?? lineMinutes }
                continue
            }

            switch mode {
            case .ingredients:
                if line.hasSuffix(":"), !line.contains(where: \.isNumber) { continue }  // "Dressing:", "Para la salsa:"
                if let parsed = IngredientLineParser.parse(line) { ingredients.append(parsed) }
            case .steps:
                steps.append(line)
            case .nutrition:
                break
            case .unknown:
                // Text between the title and the headings is the description.
                if hasHeadings {
                    summary.append(line)
                // Without headings: short lines that start with a quantity are ingredients.
                } else if let parsed = IngredientLineParser.parse(line), parsed.quantity != nil, line.count <= 70, !startsAsNumberedStep(line) {
                    ingredients.append(parsed)
                } else {
                    steps.append(line)
                }
            }
        }

        var nutrition: RecipeNutrition?
        var missing: [String] = []
        if let kcal, let protein, let carbs, let fat {
            nutrition = RecipeNutrition(values: Nutrients(energyKcal: kcal, protein: protein, carbohydrates: carbs, fat: fat), basis: .perServing)
            missing.append("Check that the nutrition values are per serving")
        } else if kcal != nil || protein != nil || carbs != nil || fat != nil {
            missing.append("Nutrition (only partly found)")
        } else {
            missing.append("Nutrition")
        }
        if title.isEmpty { missing.insert("Title", at: 0) }
        if ingredients.isEmpty { missing.append("Ingredients") }
        if steps.isEmpty { missing.append("Instructions") }
        if servings == nil { missing.append("Servings") }

        let draft = RecipeDraft(
            title: title,
            summary: summary.joined(separator: "\n"),
            servings: min(max(servings ?? 1, 1), 100),
            prepMinutes: minutes.map { min($0, 1440) },
            ingredients: ingredients,
            instructions: steps.joined(separator: "\n"),
            nutrition: nutrition,
            source: source.isEmpty ? "Imported text" : source,
            notes: notes.joined(separator: "\n")
        )
        return ImportedRecipe(draft: draft, missing: missing)
    }

    // MARK: Helpers

    static func servingsValue(in key: String) -> Int? {
        let words = key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        // Nouns: the number is usually before ("4 raciones"), sometimes after ("Raciones: 4").
        let servingWords: Set<String> = [
            "servings", "serving", "raciones", "racion", "personas", "people", "porciones", "comensales",
            // "Ingredients (1 bowl)": a bowl, plate or portion is one serving.
            "bowl", "bowls", "bol", "boles", "cuenco", "cuencos", "plato", "platos", "plate", "plates", "portion", "portions"
        ]
        // Verbs: the number is after ("serves 2"); in "makes about 23, serves 2" the 23 is not the servings.
        let servingVerbs: Set<String> = ["serves", "makes", "yield", "yields", "rinde"]
        for (index, word) in words.enumerated() {
            if servingVerbs.contains(word) {
                if index + 1 < words.count, let value = Int(words[index + 1]), (1...100).contains(value) { return value }
            } else if servingWords.contains(word) {
                if index > 0, let value = Int(words[index - 1]), (1...100).contains(value) { return value }
                if index + 1 < words.count, let value = Int(words[index + 1]), (1...100).contains(value) { return value }
            }
        }
        return nil
    }

    static func minutesValue(in key: String) -> Int? {
        let words = key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var total = 0
        var found = false
        for (index, word) in words.enumerated() where index > 0 {
            guard let value = Int(words[index - 1]) else { continue }
            if ["min", "mins", "minute", "minutes", "minuto", "minutos"].contains(word) { total += value; found = true }
            if ["h", "hr", "hrs", "hour", "hours", "hora", "horas"].contains(word) { total += value * 60; found = true }
        }
        return found && total > 0 ? total : nil
    }

    /// A number written right before `unitBefore` ("450 kcal", preferred so that
    /// "1938 kJ / 463 kcal" gives 463), or right after one of `labels`
    /// ("protein: 25 g", "proteínas 25g").
    static func number(after labels: [String], in key: String, unitBefore: String? = nil) -> Double? {
        if let unit = unitBefore, let range = key.range(of: " " + unit) ?? key.range(of: unit) {
            let before = key[..<range.lowerBound].reversed().prefix { $0.isNumber || $0 == "." || $0 == "," }
            let digits = String(before.reversed())
            if !digits.isEmpty, let value = Double(digits.replacingOccurrences(of: ",", with: ".")) { return value }
        }
        for label in labels {
            guard let range = key.range(of: label) else { continue }
            // "~342 cals", "≈ 51.5 g": approximate values written by the source, read as written.
            let rest = key[range.upperBound...].drop { " :-=~≈".contains($0) }
            let digits = rest.prefix { $0.isNumber || $0 == "." || $0 == "," }
            if !digits.isEmpty, let value = Double(digits.replacingOccurrences(of: ",", with: ".")) { return value }
        }
        // The number before the label: "50g protein", "30 g de proteína", "330 calories".
        for label in labels {
            guard let range = key.range(of: label) else { continue }
            func trimmed(_ text: Substring) -> Substring {
                var text = text
                while text.last == " " { text.removeLast() }
                return text
            }
            var before = trimmed(key[..<range.lowerBound])
            if before.hasSuffix(" de") { before = trimmed(before.dropLast(3)) }
            if before.hasSuffix("gr") { before = before.dropLast(2) } else if before.hasSuffix("g") { before = before.dropLast() }
            before = trimmed(before)
            let digits = String(before.reversed().prefix { $0.isNumber || $0 == "." || $0 == "," }.reversed())
            if digits.first?.isNumber == true, let value = Double(digits.replacingOccurrences(of: ",", with: ".")) { return value }
        }
        return nil
    }

    /// Whether `key` is one of `headings`, alone or followed by a short note:
    /// "ingredients", "ingredients (1 bowl)", "how to make it". With digits,
    /// "Preparación: 15 min" is a time, not the steps heading.
    static func isHeading(_ key: String, _ headings: [String], allowDigits: Bool, maxLength: Int = 45) -> Bool {
        let key = key.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        if !allowDigits, key.contains(where: \.isNumber) { return false }
        return headings.contains { heading in
            key == heading || ((key.hasPrefix(heading + " ") || key.hasPrefix(heading + ":")) && key.count <= maxLength)
        }
    }

    /// A named ingredient section ("NUGGETS (makes about 23, serves 2):", "Para la masa:"):
    /// a short line ending in ":" or in capitals, followed by lines with quantities.
    static func isSectionHeading(_ line: String, following: [String]) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        let letters = text.filter(\.isLetter)
        let shouty = !letters.isEmpty && letters.allSatisfy(\.isUppercase) && text.count <= 50
        guard text.hasSuffix(":") || shouty, text.count <= 80, sentenceCount(Validation.comparisonKey(text)) < 2 else {
            return false
        }
        return following.prefix(3).filter { IngredientLineParser.parse($0)?.quantity != nil }.count >= 2
    }

    /// Phrases that make a time in a title the recipe's time: "made in 15 minutes".
    private static let timeLabels = ["listo en", "lista en", "hecho en", "ready in", "done in", "made in", "tiempo total", "total time"]

    /// Lines starting with these are nutrition: "Protein: 30 g", "Macros: 350 kcal".
    private static let nutrientLabelWords = [
        "calorias", "calories", "energia", "energy", "kcal", "proteina", "protein", "carbohidratos", "hidratos",
        "carbohydrates", "carbs", "grasa", "fat", "macros", "per serving", "por racion"
    ]

    /// Words that metadata lines are made of (servings, times, nutrition).
    private static let metadataWords: Set<String> = [
        "tiempo", "de", "preparacion", "elaboracion", "activo", "preparation", "time", "prep", "active", "coccion",
        "horno", "cooking", "cook", "cocinado", "total", "listo", "lista", "en", "ready", "in", "done", "made", "hecho",
        "takes", "duracion", "aprox", "aproximadamente", "unos", "unas", "about", "approx", "approximately", "around",
        "raciones", "racion", "porciones", "porcion", "personas", "persona", "comensales", "servings", "serving",
        "serves", "people", "pax", "rinde", "yield", "makes", "bowl", "bowls", "bol", "boles", "cuenco", "cuencos",
        "plato", "platos", "plate", "plates", "portion", "portions", "calorias", "caloria", "calories", "calorie",
        "cals", "cal", "energia", "energy", "kcal", "kj", "proteinas", "proteina", "proteins", "protein", "prot",
        "hidratos", "carbono", "carbohidratos", "carbohidrato", "carbohydrates", "carbohydrate", "carbs", "grasas",
        "totales", "grasa", "lipidos", "fats", "fat", "saturadas", "saturated", "fibra", "fiber", "fibre", "azucares",
        "sugar", "sugars", "sal", "salt", "sodio", "g", "gr", "mg", "ml", "h", "hr", "hrs", "hora", "horas", "hour",
        "hours", "min", "mins", "minuto", "minutos", "minute", "minutes", "m", "por", "per", "receta", "completa",
        "whole", "recipe", "y", "and", "the", "of", "para", "macros", "valores", "nutricionales", "info", "nutricional"
    ]

    /// True for "Para 4 personas · 45 min" or "Calorías: 463 kcal"; false for a title
    /// or a step that happens to mention a time or a quantity.
    static func isMostlyMetadata(_ key: String) -> Bool {
        let words = key.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 2 }
        return words.filter { !metadataWords.contains($0) }.count <= 1
    }

    /// Sentences in a line: "330 calories. 50g protein. Quick." has 3. A sentence
    /// ends with . ! or ? followed by a space or the end ("1.5 kg" is one).
    static func sentenceCount(_ key: String) -> Int {
        let characters = Array(key)
        var count = 0
        var hasContent = false
        for (index, character) in characters.enumerated() {
            if character.isLetter || character.isNumber { hasContent = true }
            let endsSentence = ".!?".contains(character) && (index + 1 == characters.count || characters[index + 1] == " ")
            if endsSentence, hasContent {
                count += 1
                hasContent = false
            }
        }
        return count + (hasContent ? 1 : 0)
    }

    /// "Giant Protein Reese’s — The best sweet recipe…" -> the name and the rest.
    static func nameAndRest(_ line: String) -> (String, String)? {
        let separators = [" — ", " – ", " - "]
        guard let range = separators.compactMap({ line.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) else {
            return nil
        }
        let name = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        let rest = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard (3...80).contains(name.count), !name.contains(where: { ".!?".contains($0) }), !rest.isEmpty else {
            return nil
        }
        return (name, rest)
    }

    private static let fractionCharacters = "½¼¾⅓⅔⅛"

    private static func isQuantityCharacter(_ character: Character) -> Bool {
        (character.isASCII && character.isNumber) || ".,/".contains(character) || fractionCharacters.contains(character)
    }

    /// "60g", "250 ml": an amount in grams or millilitres.
    private static func isMetric(_ amount: String) -> Bool {
        let afterNumber = amount.drop { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }
        guard afterNumber.count < amount.count else { return false }
        let unit = afterNumber.drop { $0 == " " }.prefix { $0.isLetter }
        return ["g", "gr", "kg", "mg", "ml", "l"].contains(unit.lowercased())
    }

    /// "Greek yogurt — ⅓ cup / 60g" -> "60g Greek yogurt (⅓ cup)"; "Harina: 200 g" ->
    /// "200 g Harina". Grams or millilitres are preferred when several amounts are
    /// given; the others are kept in brackets. Other lines are returned unchanged.
    static func quantityFirst(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        while let first = text.first, "-•*·".contains(first) {
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        let separators = [" — ", " – ", " - ", ": "]
        guard let range = separators.compactMap({ text.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) else {
            return line
        }
        let name = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        let amount = text[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ~≈"))
        guard let nameStart = name.first, !isQuantityCharacter(nameStart), !nameStart.isNumber,
              let amountStart = amount.first, amountStart.isNumber || fractionCharacters.contains(amountStart),
              !valueLabels.contains(Validation.comparisonKey(name)) else {
            return line  // not "name — amount", or a metadata line such as "Calories: 342"
        }
        let alternatives = amount.components(separatedBy: " / ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let chosen = alternatives.first(where: isMetric) ?? alternatives[0]
        let extras = alternatives.filter { $0 != chosen }

        let numberEnd = chosen.firstIndex { !isQuantityCharacter($0) } ?? chosen.endIndex
        let unit = chosen[numberEnd...].drop { $0 == " " }.prefix { $0.isLetter }
        let quantityEnd = unit.isEmpty ? numberEnd : unit.endIndex
        let quantity = String(chosen[..<quantityEnd])
        let tail = chosen[quantityEnd...].trimmingCharacters(in: .whitespaces)

        var result = "\(quantity) \(name)"
        if !tail.isEmpty { result += " \(tail)" }
        if !extras.isEmpty { result += " (\(extras.joined(separator: ", ")))" }
        return result
    }

    /// "Raciones" followed by "4 raciones" -> "Raciones: 4 raciones".
    static func mergingValueLines(_ lines: [String]) -> [String] {
        var merged: [String] = []
        var index = 0
        while index < lines.count {
            let label = Validation.comparisonKey(lines[index]).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if valueLabels.contains(label), index + 1 < lines.count, lines[index + 1].contains(where: \.isNumber) {
                merged.append(lines[index] + " " + lines[index + 1])
                index += 2
            } else {
                merged.append(lines[index])
                index += 1
            }
        }
        return merged
    }

    /// The text of a .txt file: UTF-8 (with or without BOM), UTF-16 with BOM, or
    /// Windows-1252 (Notepad's old default). Nil if it is not text.
    public static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(data: data, encoding: .windowsCP1252)
    }

    static func firstURL(in line: String) -> String? {
        line.split(separator: " ").first { $0.hasPrefix("http://") || $0.hasPrefix("https://") }.map(String.init)
    }

    /// "1. Cook…" or "2) Mix…": a numbered step, not an ingredient.
    static func startsAsNumberedStep(_ line: String) -> Bool {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2 else { return false }
        let next = line.dropFirst(digits.count).first
        return next == "." || next == ")"
    }
}
