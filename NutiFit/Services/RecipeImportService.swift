import Foundation
import PDFKit
import UniformTypeIdentifiers

/// The outcome of any import. It always ends in the review screen; nothing is saved here.
struct ImportResult: Identifiable {
    let id = UUID()
    var drafts: [RecipeDraft]
    /// True when the source didn't allow reading the recipe (login wall, private post…).
    var isRestricted: Bool
    var notices: [String]
}

/// Fetches and converts recipes from links, documents and pasted text into
/// `RecipeDraft`s (the common internal format). Parsing lives in NutiFitCore;
/// this type only does I/O. It never logs in, never spoofs a browser and never
/// works around platform restrictions.
@MainActor
struct RecipeImportService {
    var session: URLSession = .shared
    var catalog: FoodCatalog = .bundled

    static let docxType = UTType(filenameExtension: "docx") ?? UTType(importedAs: "org.openxmlformats.wordprocessingml.document")
    static let supportedDocumentTypes: [UTType] = [.plainText, .utf8PlainText, .text, .pdf, docxType]

    private static let maxDownloadBytes = 5 * 1024 * 1024
    private static let userAgent = "NutiFit/1.0 (iPhone; recipe import)"

    // MARK: Links

    func importLink(_ input: String) async throws -> ImportResult {
        guard let url = SourceLinkClassifier.url(from: input) else {
            throw AppError.validation("That doesn’t look like a web link. Paste the full address, for example https://…")
        }
        let platform = SourceLinkClassifier.platform(for: url)
        switch platform {
        case .youtube, .tiktok, .instagram:
            var oEmbed: OEmbedResponse?
            if let endpoint = SourceLinkClassifier.oEmbedURL(for: url) {
                oEmbed = try? await fetch(endpoint).flatMap(OEmbedResponse.decode)
            }
            // The public page's metadata (what link previews show). TikTok pages are
            // script-only, so the official oEmbed caption is used instead.
            var html: String?
            if platform != .tiktok {
                html = try? await fetchHTML(url)
            }
            if oEmbed == nil && html == nil {
                throw AppError.offline
            }
            let output = SocialPostImporter.importPost(.init(url: url, platform: platform, oEmbed: oEmbed, html: html))
            return finish(ImportResult(drafts: output.drafts, isRestricted: output.isRestricted, notices: output.notices))

        default:
            let html: String
            do {
                html = try await fetchHTML(url)
            } catch AppError.importRestricted(let message) {
                var content = RecipeContent(source: RecipeSource(platform: platform, url: url.absoluteString, name: url.host))
                if platform == .cookidoo { content.categories = [.thermomix] }
                return finish(ImportResult(drafts: [RecipeDraft(content: content, notices: [message])], isRestricted: true, notices: [message]))
            }
            let output = WebPageRecipeImporter.importPage(html: html, url: url)
            let restricted = !output.drafts.contains(where: \.hasRecipeData)
            return finish(ImportResult(drafts: output.drafts, isRestricted: restricted, notices: output.notices))
        }
    }

    // MARK: Documents

    /// Reads a TXT, PDF or DOCX file chosen in the Files app.
    func importDocument(at url: URL) throws -> ImportResult {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let fileName = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        let text: String
        do {
            if type?.conforms(to: .pdf) == true {
                text = try pdfText(at: url)
            } else if type == Self.docxType || url.pathExtension.lowercased() == "docx" {
                text = try DocumentTextExtractor.text(fromDOCX: Data(contentsOf: url))
            } else if type?.conforms(to: .text) == true || url.pathExtension.lowercased() == "txt" {
                text = try DocumentTextExtractor.text(fromPlainText: Data(contentsOf: url))
            } else {
                throw AppError.importFailed("NutiFit can import TXT, PDF and DOCX files.")
            }
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.from(error)
        }

        let source = RecipeSource(platform: .document, name: fileName)
        var drafts = PlainTextRecipeParser().parse(text, source: source).filter(\.hasRecipeData)
        var notices: [String] = []
        if drafts.isEmpty {
            let notice = "No ingredients or steps were recognised in “\(fileName)”. The text was added to the description so you can complete the recipe."
            notices.append(notice)
            let title = (fileName as NSString).deletingPathExtension
            drafts = [RecipeDraft(content: RecipeContent(title: title, summary: String(text.prefix(2000)), source: source), notices: [notice])]
        } else if drafts.count > 1 {
            notices.append("This document contains \(drafts.count) recipes. Choose the one to import.")
        }
        return finish(ImportResult(drafts: drafts, isRestricted: false, notices: notices))
    }

    /// Text layer of a PDF via PDFKit. Scanned PDFs have no text layer.
    func pdfText(at url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else {
            throw AppError.importFailed("This PDF couldn’t be opened.")
        }
        if document.isLocked {
            throw AppError.importFailed("This PDF is password protected.")
        }
        let text = document.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            throw AppError.importFailed("This PDF has no selectable text (it may be a scanned image). Copy the text manually or enter the recipe by hand.")
        }
        return text
    }

    // MARK: Pasted text

    func importText(_ text: String, sourceURL: String? = nil) -> ImportResult {
        var platform = SourcePlatform.pastedText
        if let sourceURL, let url = SourceLinkClassifier.url(from: sourceURL) {
            platform = SourceLinkClassifier.platform(for: url)
        }
        let source = RecipeSource(platform: platform, url: sourceURL.flatMap { SourceLinkClassifier.url(from: $0)?.absoluteString })
        var drafts = PlainTextRecipeParser().parse(text, source: source)
        var notices: [String] = []
        if !drafts.contains(where: \.hasRecipeData) {
            let notice = "No ingredients or steps were recognised. The text was added to the description."
            notices.append(notice)
            drafts = [RecipeDraft(content: RecipeContent(summary: text, source: source), notices: [notice])]
        }
        return finish(ImportResult(drafts: drafts, isRestricted: false, notices: notices))
    }

    // MARK: Helpers

    /// Pre-links only unambiguous catalog matches; everything else is left for review.
    private func finish(_ result: ImportResult) -> ImportResult {
        var result = result
        for index in result.drafts.indices {
            DraftPreparation.linkUnambiguousFoods(&result.drafts[index].content, catalog: catalog)
        }
        return result
    }

    private func fetch(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }

    private func fetchHTML(_ url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AppError.importFailed("Unexpected response from the website.") }
        switch http.statusCode {
        case 200..<300:
            break
        case 401, 403, 451:
            throw AppError.importRestricted("This site doesn’t allow other apps to read this page (it may require signing in). Paste the recipe text or enter it manually.")
        case 404, 410:
            throw AppError.importFailed("The page wasn’t found. Check the link.")
        case 429:
            throw AppError.importFailed("The site is limiting requests right now. Try again later.")
        default:
            throw AppError.importFailed("The site returned an error (HTTP \(http.statusCode)).")
        }
        guard data.count <= Self.maxDownloadBytes else { throw AppError.importFailed("The page is too large to import.") }
        if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            return text
        }
        throw AppError.importFailed("The page’s text couldn’t be read.")
    }
}
