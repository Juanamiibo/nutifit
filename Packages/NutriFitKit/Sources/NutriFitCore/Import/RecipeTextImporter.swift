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
    private static let ingredientHeadings = ["ingredients", "ingredientes", "ingredient list"]
    private static let stepHeadings = [
        "instructions", "directions", "method", "preparation", "steps",
        "preparacion", "elaboracion", "pasos", "modo de preparacion", "instrucciones"
    ]

    public static func parse(_ text: String) -> ImportedRecipe {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var title = ""
        var ingredients: [IngredientLine] = []
        var steps: [String] = []
        var servings: Int?
        var minutes: Int?
        var source = ""
        var kcal: Double?, protein: Double?, carbs: Double?, fat: Double?
        enum Mode { case unknown, ingredients, steps }
        var mode = Mode.unknown

        for raw in lines {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#*").union(.whitespaces))
            let key = Validation.comparisonKey(line).trimmingCharacters(in: CharacterSet(charactersIn: ":"))

            if ingredientHeadings.contains(key) { mode = .ingredients; continue }
            if stepHeadings.contains(key) { mode = .steps; continue }

            if source.isEmpty, let url = firstURL(in: line) {
                source = url
                if line == url { continue }
            }

            // Metadata lines: servings, time and nutrition.
            var isMetadata = false
            if servings == nil, let value = servingsValue(in: key) { servings = value; isMetadata = true }
            if minutes == nil, let value = minutesValue(in: key) { minutes = value; isMetadata = true }
            if let value = number(after: ["kcal", "calorias", "calories", "energia", "energy"], in: key, unitBefore: "kcal") { kcal = kcal ?? value; isMetadata = true }
            if let value = number(after: ["proteinas", "proteina", "protein"], in: key) { protein = protein ?? value; isMetadata = true }
            if let value = number(after: ["hidratos de carbono", "carbohidratos", "hidratos", "carbohydrates", "carbs"], in: key) { carbs = carbs ?? value; isMetadata = true }
            if let value = number(after: ["grasas", "grasa", "fat", "fats"], in: key) { fat = fat ?? value; isMetadata = true }
            if isMetadata && line.count <= 80 && mode != .steps { continue }

            if title.isEmpty && mode == .unknown {
                title = String(line.prefix(RecipeRules.maximumTitleLength))
                continue
            }

            switch mode {
            case .ingredients:
                if let parsed = IngredientLineParser.parse(line) { ingredients.append(parsed) }
            case .steps:
                steps.append(line)
            case .unknown:
                // Without headings: short lines that start with a quantity are ingredients.
                if let parsed = IngredientLineParser.parse(line), parsed.quantity != nil, line.count <= 70, !startsAsNumberedStep(line) {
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
            servings: min(max(servings ?? 1, 1), 100),
            prepMinutes: minutes.map { min($0, 1440) },
            ingredients: ingredients,
            instructions: steps.joined(separator: "\n"),
            nutrition: nutrition,
            source: source.isEmpty ? "Imported text" : source
        )
        return ImportedRecipe(draft: draft, missing: missing)
    }

    // MARK: Helpers

    static func servingsValue(in key: String) -> Int? {
        let words = key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let servingWords: Set<String> = ["servings", "serving", "serves", "raciones", "racion", "personas", "people", "porciones", "comensales"]
        for (index, word) in words.enumerated() {
            if servingWords.contains(word) {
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

    /// A number written right after one of `labels` ("protein: 25 g", "proteínas 25g"),
    /// or, for calories, right before "kcal" ("450 kcal").
    static func number(after labels: [String], in key: String, unitBefore: String? = nil) -> Double? {
        for label in labels {
            guard let range = key.range(of: label) else { continue }
            let rest = key[range.upperBound...].drop { $0 == " " || $0 == ":" || $0 == "-" || $0 == "=" }
            let digits = rest.prefix { $0.isNumber || $0 == "." || $0 == "," }
            if !digits.isEmpty, let value = Double(digits.replacingOccurrences(of: ",", with: ".")) { return value }
        }
        if let unit = unitBefore, let range = key.range(of: " " + unit) ?? key.range(of: unit) {
            let before = key[..<range.lowerBound].reversed().prefix { $0.isNumber || $0 == "." || $0 == "," }
            let digits = String(before.reversed())
            if !digits.isEmpty, let value = Double(digits.replacingOccurrences(of: ",", with: ".")) { return value }
        }
        return nil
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
