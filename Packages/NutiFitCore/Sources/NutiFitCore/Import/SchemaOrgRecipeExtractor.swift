import Foundation

/// Extracts recipes described with schema.org `Recipe` markup in JSON-LD,
/// which most recipe websites, food blogs and Cookidoo pages publish so that
/// search engines can show rich results.
public enum SchemaOrgRecipeExtractor {

    public static func extract(fromHTML html: String, pageURL: URL?, platform: SourcePlatform = .website) -> [RecipeDraft] {
        var drafts: [RecipeDraft] = []
        for block in HTMLUtilities.jsonLDBlocks(in: html) {
            guard let data = block.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { continue }
            for node in recipeNodes(in: json) {
                drafts.append(draft(from: node, pageURL: pageURL, platform: platform))
            }
        }
        return drafts
    }

    // MARK: - Finding Recipe nodes

    static func recipeNodes(in json: Any) -> [[String: Any]] {
        var found: [[String: Any]] = []
        func visit(_ value: Any, depth: Int) {
            guard depth < 8 else { return }
            if let array = value as? [Any] {
                array.forEach { visit($0, depth: depth + 1) }
            } else if let object = value as? [String: Any] {
                if isRecipe(object) {
                    found.append(object)
                    return
                }
                for key in ["@graph", "mainEntity", "mainEntityOfPage", "itemListElement", "item"] {
                    if let child = object[key] { visit(child, depth: depth + 1) }
                }
            }
        }
        visit(json, depth: 0)
        return found
    }

    private static func isRecipe(_ object: [String: Any]) -> Bool {
        if let type = object["@type"] as? String { return type.caseInsensitiveCompare("Recipe") == .orderedSame }
        if let types = object["@type"] as? [Any] {
            return types.contains { ($0 as? String)?.caseInsensitiveCompare("Recipe") == .orderedSame }
        }
        return false
    }

    // MARK: - Mapping

    static func draft(from node: [String: Any], pageURL: URL?, platform: SourcePlatform) -> RecipeDraft {
        var content = RecipeContent()
        content.title = clean(string(node["name"]) ?? string(node["headline"]) ?? "")
        content.summary = clean(string(node["description"]) ?? "")

        let ingredientValues = node["recipeIngredient"] ?? node["ingredients"]
        content.ingredients = strings(ingredientValues)
            .map(clean)
            .filter { !$0.isEmpty }
            .map(IngredientLineParser.parse)

        content.steps = instructions(node["recipeInstructions"])

        let total = string(node["totalTime"]).flatMap(DurationParser.minutes(fromISO8601:))
        let prep = string(node["prepTime"]).flatMap(DurationParser.minutes(fromISO8601:))
        let cook = string(node["cookTime"]).flatMap(DurationParser.minutes(fromISO8601:))
        if let total {
            content.prepMinutes = total
        } else if prep != nil || cook != nil {
            content.prepMinutes = (prep ?? 0) + (cook ?? 0)
        }

        content.servings = servings(node["recipeYield"] ?? node["yield"])

        let categoryText = (strings(node["recipeCategory"]) + strings(node["keywords"]) + [content.title]).joined(separator: " ")
        content.categories = categories(from: categoryText)
        content.mealTypes = mealTypes(from: categoryText)

        let url = string(node["url"]).flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL } ?? pageURL
        content.source = RecipeSource(
            platform: platform,
            url: url?.absoluteString,
            name: string((node["publisher"] as? [String: Any])?["name"]),
            author: author(node["author"])
        )

        let nutrition = sourceNutrition(node["nutrition"])
        var notices: [String] = []
        if let yield = string(node["recipeYield"]), content.servings == nil, !yield.isEmpty {
            notices.append("The source lists the yield as “\(yield)”. Enter the number of servings.")
        }
        return RecipeDraft(content: content, sourceNutrition: nutrition, notices: notices)
    }

    static func instructions(_ value: Any?) -> [String] {
        guard let value else { return [] }
        if let text = value as? String {
            // Some sites put all steps in one string, possibly as HTML.
            return HTMLUtilities.text(from: text)
                .components(separatedBy: "\n")
                .compactMap { PlainTextRecipeParser.cleanStep(clean($0)) }
        }
        if let array = value as? [Any] {
            return array.flatMap { instructions($0) }
        }
        if let object = value as? [String: Any] {
            if let elements = object["itemListElement"] {
                return instructions(elements)          // HowToSection
            }
            if let text = string(object["text"]) ?? string(object["name"]) {
                return instructions(text)              // HowToStep / HowToDirection
            }
        }
        return []
    }

    static func servings(_ value: Any?) -> Double? {
        if let number = value as? Double, number > 0 { return number }
        if let number = value as? Int, number > 0 { return Double(number) }
        if let array = value as? [Any] {
            for element in array { if let s = servings(element) { return s } }
            return nil
        }
        guard let text = string(value)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        // Ranges ("4-6") are not resolved automatically.
        if text.range(of: #"\d\s*[-–]\s*\d"#, options: .regularExpression) != nil { return nil }
        if let plain = Double(text.replacingOccurrences(of: ",", with: ".")), plain > 0 { return plain }
        if let fromText = PlainTextRecipeParser.servings(in: text) { return fromText }
        // "4" followed by an unknown word, e.g. "4 pancakes": a count of portions.
        let scanner = text.prefix { $0.isNumber }
        if let leading = Double(scanner), leading > 0, text.count < 30 { return leading }
        return nil
    }

    static func sourceNutrition(_ value: Any?) -> SourceNutrition? {
        guard let object = value as? [String: Any] else { return nil }
        var result = SourceNutrition()
        if let calories = string(object["calories"]) ?? number(object["calories"]).map({ String($0) }) {
            let lower = calories.lowercased()
            if let amount = firstNumber(in: lower) {
                // kJ → kcal is an exact definition (1 kcal = 4.184 kJ).
                result.energyKcal = lower.contains("kj") && !lower.contains("kcal") ? amount / 4.184 : amount
            }
        }
        result.protein = grams(object["proteinContent"])
        result.carbohydrates = grams(object["carbohydrateContent"])
        result.fat = grams(object["fatContent"])
        return result.isEmpty ? nil : result
    }

    // MARK: - Category heuristics (suggestions only; the user reviews them)

    static func categories(from text: String) -> [RecipeCategory] {
        let lower = text.lowercased()
        var result: [RecipeCategory] = []
        if ["breakfast", "brunch", "desayuno", "desayunos"].contains(where: lower.contains) { result.append(.breakfasts) }
        if ["dinner", "cena", "cenas", "supper"].contains(where: lower.contains) { result.append(.dinners) }
        if ["main course", "main dish", "lunch", "comida", "plato principal", "segundo plato", "primer plato"].contains(where: lower.contains) { result.append(.meals) }
        if ThermomixDetector.looksLikeThermomix(lower) { result.append(.thermomix) }
        return result
    }

    static func mealTypes(from text: String) -> [MealType] {
        let lower = text.lowercased()
        var result: [MealType] = []
        if ["breakfast", "brunch", "desayuno"].contains(where: lower.contains) { result.append(.breakfast) }
        if ["lunch", "main course", "main dish", "comida", "almuerzo", "plato principal"].contains(where: lower.contains) { result.append(.lunch) }
        if ["snack", "merienda", "aperitivo", "tentempié"].contains(where: lower.contains) { result.append(.snack) }
        if ["dinner", "cena", "supper"].contains(where: lower.contains) { result.append(.dinner) }
        return result
    }

    // MARK: - JSON helpers

    static func string(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        case let array as [Any]: return array.lazy.compactMap { string($0) }.first
        case let object as [String: Any]: return string(object["name"]) ?? string(object["@value"]) ?? string(object["text"])
        default: return nil
        }
    }

    static func strings(_ value: Any?) -> [String] {
        switch value {
        case let text as String:
            return text.contains(",") && !text.contains(" ") ? text.components(separatedBy: ",") : [text]
        case let array as [Any]:
            return array.compactMap { string($0) }
        case let object as [String: Any]:
            return string(object).map { [$0] } ?? []
        default:
            return []
        }
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func author(_ value: Any?) -> String? {
        if let array = value as? [Any] { return array.compactMap { string($0) }.first }
        return string(value)
    }

    private static func grams(_ value: Any?) -> Double? {
        if let number = number(value) { return number }
        guard let text = string(value)?.lowercased(), let amount = firstNumber(in: text) else { return nil }
        if text.contains("mg") { return amount / 1000 }
        return amount
    }

    static func firstNumber(in text: String) -> Double? {
        guard let range = text.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression) else { return nil }
        return Double(text[range].replacingOccurrences(of: ",", with: "."))
    }

    static func clean(_ text: String) -> String {
        HTMLUtilities.decodeEntities(HTMLUtilities.stripTags(text))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
