import Foundation

/// Finds recipes in free text: TXT/PDF/DOCX content, social captions, video
/// descriptions or text pasted by the user. Works with English and Spanish headings.
///
/// Strategy:
/// 1. Every "Ingredients" heading starts a recipe. The title is the nearest
///    title-like line above it; lines in between are description/metadata.
/// 2. Ingredient lines run until a "Method/Instructions/Preparación" heading.
/// 3. Without headings (typical captions), ingredient-looking lines and
///    step-looking lines are classified one by one.
/// 4. Servings and time are read from lines like "Serves 4" or "Tiempo: 30 min".
public struct PlainTextRecipeParser: Sendable {

    public init() {}

    public func parse(_ text: String, source: RecipeSource, fallbackTitle: String? = nil) -> [RecipeDraft] {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let ingredientHeadings = lines.indices.filter { Self.isIngredientHeading(lines[$0]) }
        let isThermomix = ThermomixDetector.looksLikeThermomix(text) || source.platform == .cookidoo

        var drafts: [RecipeDraft]
        if ingredientHeadings.isEmpty {
            drafts = parseWithoutHeadings(lines, source: source, fallbackTitle: fallbackTitle).map { [$0] } ?? []
        } else {
            drafts = []
            var segmentStart = 0
            for (n, headingIndex) in ingredientHeadings.enumerated() {
                let nextHeading = n + 1 < ingredientHeadings.count ? ingredientHeadings[n + 1] : lines.count
                // The next recipe's title belongs to the next segment.
                let nextTitleIndex = n + 1 < ingredientHeadings.count
                    ? titleIndex(before: nextHeading, notBefore: headingIndex + 1, in: lines) ?? nextHeading
                    : lines.count
                let titleIdx = titleIndex(before: headingIndex, notBefore: segmentStart, in: lines)
                let draft = parseSegment(
                    lines: lines,
                    titleIndex: titleIdx,
                    headerRange: (titleIdx.map { $0 + 1 } ?? segmentStart)..<headingIndex,
                    bodyRange: (headingIndex + 1)..<max(headingIndex + 1, nextTitleIndex),
                    source: source,
                    fallbackTitle: drafts.isEmpty ? fallbackTitle : nil
                )
                drafts.append(draft)
                segmentStart = nextTitleIndex
            }
        }

        if isThermomix {
            for i in drafts.indices where !drafts[i].content.categories.contains(.thermomix) {
                drafts[i].content.categories.append(.thermomix)
            }
        }
        return drafts
    }

    // MARK: - Segments with headings

    private func parseSegment(
        lines: [String],
        titleIndex: Int?,
        headerRange: Range<Int>,
        bodyRange: Range<Int>,
        source: RecipeSource,
        fallbackTitle: String?
    ) -> RecipeDraft {
        var content = RecipeContent(source: source)
        content.title = titleIndex.map { Self.cleanTitle(lines[$0]) } ?? fallbackTitle ?? ""

        var description: [String] = []
        for i in headerRange where !lines[i].isEmpty {
            if applyMetadata(lines[i], to: &content) { continue }
            description.append(lines[i])
        }

        var inSteps = false
        var ingredients: [RecipeIngredient] = []
        var steps: [String] = []
        for i in bodyRange {
            let line = lines[i]
            if line.isEmpty { continue }
            if Self.isInstructionHeading(line) { inSteps = true; continue }
            // Steps often mention times and portions ("2. Cook for 2 minutes"): inside the
            // method only short, unnumbered lines ("Serves 4") are read as metadata.
            let metadataAllowed = !inSteps || (line.count <= 30 && !Self.isNumberedStep(line))
            if metadataAllowed, applyMetadata(line, to: &content) { continue }
            if Self.isNoiseLine(line) { continue }
            if inSteps {
                if let step = Self.cleanStep(line) { steps.append(step) }
            } else {
                // Sub-group labels such as "For the sauce:" are skipped.
                if line.hasSuffix(":") && !IngredientLineParser.looksLikeIngredient(line) { continue }
                ingredients.append(IngredientLineParser.parse(line))
            }
        }

        content.summary = description.joined(separator: " ")
        content.ingredients = ingredients
        content.steps = steps
        return RecipeDraft(content: content)
    }

    // MARK: - Text without headings (captions, short notes)

    private func parseWithoutHeadings(_ lines: [String], source: RecipeSource, fallbackTitle: String?) -> RecipeDraft? {
        var content = RecipeContent(source: source)
        var ingredients: [RecipeIngredient] = []
        var steps: [String] = []
        var description: [String] = []
        var titleCandidate: String?

        for line in lines where !line.isEmpty {
            if Self.isNoiseLine(line) { continue }
            if applyMetadata(line, to: &content) { continue }
            if Self.isInstructionHeading(line) { continue }
            if IngredientLineParser.looksLikeIngredient(line) {
                ingredients.append(IngredientLineParser.parse(line))
            } else if Self.isNumberedStep(line) || (line.count > 60 && !ingredients.isEmpty) {
                if let step = Self.cleanStep(line) { steps.append(step) }
            } else if titleCandidate == nil && line.count <= 80 && ingredients.isEmpty {
                titleCandidate = Self.cleanTitle(line)
            } else {
                description.append(line)
            }
        }
        guard !ingredients.isEmpty || !steps.isEmpty else { return nil }
        content.title = fallbackTitle ?? titleCandidate ?? ""
        if fallbackTitle != nil, let titleCandidate { description.insert(titleCandidate, at: 0) }
        content.summary = description.joined(separator: " ")
        content.ingredients = ingredients
        content.steps = steps
        return RecipeDraft(content: content)
    }

    // MARK: - Metadata

    /// Reads servings/time from a line. Returns true if the line was pure metadata.
    @discardableResult
    func applyMetadata(_ line: String, to content: inout RecipeContent) -> Bool {
        guard line.count <= 80 else { return false }
        var consumed = false
        if content.servings == nil, let servings = Self.servings(in: line) {
            content.servings = servings
            consumed = true
        }
        if let minutes = Self.minutes(in: line) {
            if content.prepMinutes == nil || Self.isTotalTimeLine(line) { content.prepMinutes = minutes }
            consumed = true
        }
        return consumed
    }

    /// "Serves 4", "Servings: 4", "Yield: 4 servings", "Makes 12", "4 portions",
    /// "Raciones: 4", "Para 4 personas", "4 comensales".
    public static func servings(in line: String) -> Double? {
        let patterns = [
            #"(?i)\b(?:serves|servings?|yield|yields|makes|portions?|raciones|racion|ración|porciones|comensales|personas)\s*[:\-]?\s*(\d+(?:[.,]\d+)?)\b"#,
            #"(?i)\bpara\s+(\d+(?:[.,]\d+)?)\s+(?:personas|raciones|porciones|comensales)\b"#,
            #"(?i)\b(\d+(?:[.,]\d+)?)\s+(?:servings?|portions?|people|persons|raciones|porciones|personas|comensales)\b"#
        ]
        for pattern in patterns {
            if let value = firstCapture(pattern, in: line), let number = Double(value.replacingOccurrences(of: ",", with: ".")), number > 0 {
                // A range such as "4-6 servings" is not resolved automatically.
                if line.range(of: #"\d\s*[-–]\s*\d"#, options: .regularExpression) != nil { return nil }
                return number
            }
        }
        return nil
    }

    /// Minutes from "Prep time: 15 min", "Total time 1 h 20 min", "Tiempo: 45 minutos", "Ready in 30 minutes".
    ///
    /// The keyword must be among the first three words, so a step such as
    /// "Cook for 2 minutes per side" is not mistaken for the recipe's time.
    public static func minutes(in line: String) -> Int? {
        let lower = IngredientLineParser.stripBullet(line).lowercased()
        guard lower.count <= 60 else { return nil }
        let leadingWords = lower.split(whereSeparator: { $0 == " " || $0 == ":" }).prefix(3).joined(separator: " ")
        let startsLikeTime = ["prep", "total", "ready in", "takes", "duración", "duracion"].contains { leadingWords.hasPrefix($0) }
        guard startsLikeTime || leadingWords.contains("time") || leadingWords.contains("tiempo") else { return nil }
        return DurationParser.minutes(fromText: lower)
    }

    private static func isTotalTimeLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        return lower.contains("total") || lower.contains("ready in")
    }

    // MARK: - Line classification

    static func isIngredientHeading(_ line: String) -> Bool {
        heading(line, matches: ["ingredients", "ingredient list", "ingredientes", "you will need", "you'll need", "what you need", "necesitas", "lo que necesitas"])
    }

    static func isInstructionHeading(_ line: String) -> Bool {
        heading(line, matches: ["instructions", "directions", "method", "preparation", "steps", "how to make it", "how to make",
                                "preparación", "preparacion", "elaboración", "elaboracion", "modo de preparación",
                                "modo de preparacion", "pasos", "procedimiento", "instrucciones"])
    }

    private static func heading(_ line: String, matches words: [String]) -> Bool {
        guard line.count <= 40 else { return false }
        var text = IngredientLineParser.stripBullet(line).lowercased()
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " :.-–#*"))
        // Strip trailing emoji/symbols.
        while let last = text.unicodeScalars.last, !CharacterSet.alphanumerics.contains(last) {
            text.unicodeScalars.removeLast()
        }
        return words.contains { text == $0 || text.hasPrefix($0 + " ") || text.hasPrefix($0 + ":") || text.hasPrefix($0 + " (") }
    }

    static func isNumberedStep(_ line: String) -> Bool {
        line.range(of: #"^(?i)(step|paso)?\s*\d+\s*[\.\):\-]\s*\S"#, options: .regularExpression) != nil
    }

    /// Hashtags, mentions-only lines, "link in bio"…
    static func isNoiseLine(_ line: String) -> Bool {
        let words = line.split(separator: " ")
        if !words.isEmpty, words.allSatisfy({ $0.hasPrefix("#") || $0.hasPrefix("@") }) { return true }
        let lower = line.lowercased()
        return ["link in bio", "follow for more", "save this", "guarda esta receta", "sígueme", "sigueme"].contains { lower.contains($0) }
    }

    static func cleanStep(_ line: String) -> String? {
        var text = IngredientLineParser.stripBullet(line)
        if let range = text.range(of: #"^(?i)(step|paso)?\s*\d+\s*[\.\):\-]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    static func cleanTitle(_ line: String) -> String {
        var text = IngredientLineParser.stripBullet(line)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " :#*_=-–"))
        return text
    }

    /// Nearest line above `index` (and not before `lowerBound`) that can be a title.
    ///
    /// Looks at the block of consecutive non-empty lines just above the heading.
    /// In a short block (title + description + metadata) the title is the first
    /// candidate line; in a long block (previous recipe's steps run straight into
    /// the next title) the nearest candidate is used instead.
    private func titleIndex(before index: Int, notBefore lowerBound: Int, in lines: [String]) -> Int? {
        var end = index - 1
        while end >= lowerBound && lines[end].isEmpty { end -= 1 }
        guard end >= lowerBound else { return nil }
        var start = end
        while start - 1 >= lowerBound && !lines[start - 1].isEmpty { start -= 1 }
        let candidates = (start...end).filter { Self.isTitleCandidate(lines[$0]) }
        guard !candidates.isEmpty else { return nil }
        return (end - start + 1) <= 4 ? candidates.first : candidates.last
    }

    static func isTitleCandidate(_ line: String) -> Bool {
        !line.isEmpty
            && line.count <= 80
            && servings(in: line) == nil
            && minutes(in: line) == nil
            && !isIngredientHeading(line)
            && !isInstructionHeading(line)
            && !isNumberedStep(line)
            && !isNoiseLine(line)
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let captured = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[captured])
    }
}

/// Parses durations: ISO 8601 ("PT1H30M") and text ("1 h 20 min", "45 minutos", "1h30").
public enum DurationParser {

    public static func minutes(fromISO8601 value: String) -> Int? {
        let text = value.trimmingCharacters(in: .whitespaces).uppercased()
        guard text.hasPrefix("P") else { return nil }
        var days = 0.0, hours = 0.0, minutes = 0.0, seconds = 0.0
        var number = ""
        var inTime = false
        var sawComponent = false
        for c in text.dropFirst() {
            if c == "T" { inTime = true; continue }
            if c.isNumber || c == "." || c == "," { number.append(c == "," ? "." : c); continue }
            guard let value = Double(number) else { number = ""; continue }
            number = ""
            sawComponent = true
            switch (c, inTime) {
            case ("D", _): days = value
            case ("H", true): hours = value
            case ("M", true): minutes = value
            case ("S", true): seconds = value
            case ("W", false): days = value * 7
            default: break
            }
        }
        guard sawComponent else { return nil }
        let total = days * 1440 + hours * 60 + minutes + seconds / 60
        return total > 0 ? Int(total.rounded()) : nil
    }

    public static func minutes(fromText text: String) -> Int? {
        let lower = text.lowercased()
        var total = 0.0
        var found = false
        let hourPattern = #"(\d+(?:[.,]\d+)?)\s*(?:h|hr|hrs|hour|hours|hora|horas)\b"#
        let minutePattern = #"(\d+)\s*(?:m|min|mins|minute|minutes|minuto|minutos)\b"#
        let compactPattern = #"\b(\d+)\s*h\s*(\d{1,2})\b"#   // "1h30"
        if let compact = captures(compactPattern, in: lower), compact.count == 2,
           let h = Double(compact[0]), let m = Double(compact[1]) {
            return Int(h * 60 + m)
        }
        if let hours = captures(hourPattern, in: lower)?.first, let h = Double(hours.replacingOccurrences(of: ",", with: ".")) {
            total += h * 60
            found = true
        }
        if let mins = captures(minutePattern, in: lower)?.first, let m = Double(mins) {
            total += m
            found = true
        }
        return found && total > 0 ? Int(total.rounded()) : nil
    }

    private static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        var result: [String] = []
        for i in 1..<match.numberOfRanges {
            if let r = Range(match.range(at: i), in: text) { result.append(String(text[r])) }
        }
        return result
    }
}
