import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum DocumentExtractionError: Error, LocalizedError, Equatable {
    case unreadableText
    case notADocx
    case emptyDocument

    public var errorDescription: String? {
        switch self {
        case .unreadableText: return "The file’s text encoding could not be read."
        case .notADocx: return "This file is not a valid Word (.docx) document."
        case .emptyDocument: return "The document doesn’t contain any text."
        }
    }
}

/// Plain-text extraction for TXT and DOCX. (PDF uses PDFKit in the app target.)
public enum DocumentTextExtractor {

    /// Decodes a text file: UTF-8 (with/without BOM), UTF-16 with BOM, then Windows-1252/Latin-1.
    public static func text(fromPlainText data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            if let text = String(data: data, encoding: .utf16) { return text }
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        if let text = String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) {
            return text
        }
        throw DocumentExtractionError.unreadableText
    }

    /// Text of a Word document: one line per paragraph, tabs and line breaks kept.
    public static func text(fromDOCX data: Data) throws -> String {
        let archive: ZipArchive
        do { archive = try ZipArchive(data: data) } catch { throw DocumentExtractionError.notADocx }
        guard archive.entry("word/document.xml") != nil else { throw DocumentExtractionError.notADocx }
        let xml = try archive.contents(of: "word/document.xml")
        let text = WordXMLTextCollector.collect(from: xml)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DocumentExtractionError.emptyDocument }
        return text
    }
}

/// Collects `<w:t>` text from WordprocessingML, emitting a newline per `<w:p>`.
final class WordXMLTextCollector: NSObject, XMLParserDelegate {
    private var result = ""
    private var paragraph = ""
    private var inText = false

    static func collect(from xml: Data) -> String {
        let collector = WordXMLTextCollector()
        let parser = XMLParser(data: xml)
        parser.shouldProcessNamespaces = false
        parser.delegate = collector
        parser.parse()
        collector.flushParagraph()
        return collector.result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func flushParagraph() {
        if !paragraph.isEmpty || !result.isEmpty { result += paragraph + "\n" }
        paragraph = ""
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "w:t": inText = true
        case "w:tab": paragraph += "\t"
        case "w:br", "w:cr": paragraph += "\n"
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "w:t": inText = false
        case "w:p": flushParagraph()
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { paragraph += string }
    }
}
