import Foundation

/// Lightweight, dependency-free HTML helpers. Not a full HTML parser: only what
/// recipe import needs (meta tags, JSON-LD blocks, readable text).
public enum HTMLUtilities {

    /// Contents of every `<script type="application/ld+json">` block.
    public static func jsonLDBlocks(in html: String) -> [String] {
        matches(#"<script\b[^>]*type\s*=\s*["']?application/ld\+json["']?[^>]*>(.*?)</script>"#, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators])
            .map { block in
                block
                    .replacingOccurrences(of: "<!--", with: "")
                    .replacingOccurrences(of: "-->", with: "")
                    .replacingOccurrences(of: "<![CDATA[", with: "")
                    .replacingOccurrences(of: "]]>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
    }

    /// All `<meta>` tags as `[key: content]`, keyed by `property` or `name` (lowercased).
    public static func metaTags(in html: String) -> [String: String] {
        var result: [String: String] = [:]
        for tag in matches(#"<meta\b([^>]*)>"#, in: html, options: [.caseInsensitive]) {
            let attributes = self.attributes(in: tag)
            guard let content = attributes["content"] else { continue }
            if let key = attributes["property"] ?? attributes["name"] ?? attributes["itemprop"] {
                let lower = key.lowercased()
                if result[lower] == nil { result[lower] = decodeEntities(content) }
            }
        }
        return result
    }

    public static func title(in html: String) -> String? {
        matches(#"<title\b[^>]*>(.*?)</title>"#, in: html, options: [.caseInsensitive, .dotMatchesLineSeparators])
            .first
            .map { decodeEntities(stripTags($0)).trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Readable text with block elements turned into line breaks.
    public static func text(from html: String) -> String {
        var text = html
        for tag in ["script", "style", "noscript", "svg", "head", "nav", "footer", "form"] {
            // (?s) lets "." span line breaks inside the element.
            text = text.replacingOccurrences(of: "(?is)<\(tag)\\b[^>]*>.*?</\(tag)>", with: " ", options: [.regularExpression])
        }
        text = text.replacingOccurrences(of: #"<li\b[^>]*>"#, with: "\n- ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"</?(p|div|h[1-6]|ul|ol|tr|section|article|header|table)\b[^>]*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = stripTags(text)
        text = decodeEntities(text)
        let lines = text.components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t\x{00A0}]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        // Collapse runs of blank lines.
        var result: [String] = []
        for line in lines {
            if line.isEmpty, result.last?.isEmpty ?? true { continue }
            result.append(line)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func stripTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    /// Decodes named (common) and numeric HTML entities.
    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            let c = text[index]
            if c == "&", let semicolon = text[index...].prefix(12).firstIndex(of: ";") {
                let entity = String(text[text.index(after: index)..<semicolon])
                if let decoded = decode(entity: entity) {
                    result.append(decoded)
                    index = text.index(after: semicolon)
                    continue
                }
            }
            result.append(c)
            index = text.index(after: index)
        }
        return result
    }

    private static func decode(entity: String) -> String? {
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            return UInt32(entity.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        if entity.hasPrefix("#") {
            return UInt32(entity.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        return namedEntities[entity]
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "frac12": "½", "frac14": "¼", "frac34": "¾", "deg": "°", "ndash": "–", "mdash": "—",
        "hellip": "…", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "times": "×",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ntilde": "ñ",
        "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "Ntilde": "Ñ",
        "uuml": "ü", "ccedil": "ç", "iexcl": "¡", "iquest": "¿", "ordm": "º", "ordf": "ª"
    ]

    /// Attributes of a tag fragment (`name="value"` / `name='value'` / `name=value`).
    static func attributes(in tag: String) -> [String: String] {
        var result: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#) else { return result }
        let range = NSRange(tag.startIndex..., in: tag)
        for match in regex.matches(in: tag, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: tag) else { continue }
            var value: String?
            for group in 2...4 {
                if let r = Range(match.range(at: group), in: tag) { value = String(tag[r]); break }
            }
            result[tag[nameRange].lowercased()] = value ?? ""
        }
        return result
    }

    /// First capture group of every match.
    static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }
}
