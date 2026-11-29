import Foundation

/// Turns a downloaded web page (recipe site, blog, Cookidoo) into recipe drafts.
///
/// 1. schema.org JSON-LD `Recipe` markup (most reliable).
/// 2. Fallback: readable page text parsed with `PlainTextRecipeParser`.
public enum WebPageRecipeImporter {

    public struct Output: Sendable {
        public var drafts: [RecipeDraft]
        public var usedStructuredData: Bool
        public var notices: [String]
    }

    public static func importPage(html: String, url: URL) -> Output {
        let platform = SourceLinkClassifier.platform(for: url)
        let meta = HTMLUtilities.metaTags(in: html)
        let siteName = meta["og:site_name"] ?? url.host

        var structured = SchemaOrgRecipeExtractor.extract(fromHTML: html, pageURL: url, platform: platform)
        if !structured.isEmpty {
            for i in structured.indices {
                if structured[i].content.source.name == nil { structured[i].content.source.name = siteName }
                if platform == .cookidoo, !structured[i].content.categories.contains(.thermomix) {
                    structured[i].content.categories.append(.thermomix)
                }
                if structured[i].content.summary.isEmpty, let description = meta["og:description"] ?? meta["description"] {
                    structured[i].content.summary = description
                }
            }
            return Output(drafts: structured, usedStructuredData: true, notices: [])
        }

        let source = RecipeSource(platform: platform, url: url.absoluteString, name: siteName)
        let title = meta["og:title"] ?? HTMLUtilities.title(in: html)
        let text = HTMLUtilities.text(from: html)
        var drafts = PlainTextRecipeParser().parse(text, source: source, fallbackTitle: nil).filter(\.hasRecipeData)

        var notices: [String] = []
        if drafts.isEmpty {
            let notice = platform == .cookidoo
                ? "Cookidoo didn’t share this recipe’s details publicly (it may require a subscription login). Export it as PDF from Cookidoo and import the document, paste the text, or enter it manually."
                : "This page doesn’t describe a recipe NutiFit can read. Paste the recipe text or enter it manually."
            notices.append(notice)
            var content = RecipeContent(title: title ?? "", summary: meta["og:description"] ?? "", source: source)
            if platform == .cookidoo { content.categories = [.thermomix] }
            drafts = [RecipeDraft(content: content, notices: [notice])]
        } else {
            notices.append("This page has no structured recipe data, so it was read as plain text. Check every field.")
            for i in drafts.indices {
                if drafts[i].content.title.isEmpty || drafts.count == 1 { drafts[i].content.title = title ?? drafts[i].content.title }
                drafts[i].notices += notices
            }
        }
        return Output(drafts: drafts, usedStructuredData: false, notices: notices)
    }
}
