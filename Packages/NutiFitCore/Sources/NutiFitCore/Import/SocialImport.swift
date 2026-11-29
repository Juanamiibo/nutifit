import Foundation

/// Classifies links and builds the *official, unauthenticated* endpoints NutiFit
/// may use for each platform. Nothing here bypasses logins, paywalls or
/// anti-automation measures: when a platform does not expose a post's text
/// publicly, the importer reports it and the user pastes the text or enters it.
public enum SourceLinkClassifier {

    public static func platform(for url: URL) -> SourcePlatform {
        guard let host = url.host?.lowercased() else { return .website }
        func matches(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if matches("youtube.com") || matches("youtu.be") || matches("youtube-nocookie.com") { return .youtube }
        if matches("instagram.com") || matches("instagr.am") { return .instagram }
        if matches("tiktok.com") { return .tiktok }
        if host.contains("cookidoo.") { return .cookidoo }
        return .website
    }

    /// Normalises user input ("www.site.com/recipe") into an http(s) URL.
    public static func url(from input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // Use the first link if the user pasted a whole share message.
        if let range = text.range(of: #"https?://\S+"#, options: .regularExpression) {
            text = String(text[range])
        } else if !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, host.contains(".") else { return nil }
        return url
    }

    /// Official oEmbed endpoints that need no credentials.
    /// Instagram's oEmbed requires a Meta developer access token, so it is not used.
    public static func oEmbedURL(for url: URL) -> URL? {
        let encoded = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? url.absoluteString
        switch platform(for: url) {
        case .youtube: return URL(string: "https://www.youtube.com/oembed?format=json&url=\(encoded)")
        case .tiktok: return URL(string: "https://www.tiktok.com/oembed?url=\(encoded)")
        default: return nil
        }
    }

    /// A canonical form used to detect "same source" duplicates.
    public static func canonicalSourceKey(_ string: String?) -> String? {
        guard let string, var components = URLComponents(string: string.trimmingCharacters(in: .whitespaces)),
              var host = components.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if host.hasPrefix("m.") { host.removeFirst(2) }
        // Keep the YouTube video id, drop every other query item (tracking parameters).
        var keep: [URLQueryItem] = []
        if host.contains("youtube.com"), let v = components.queryItems?.first(where: { $0.name == "v" }) { keep = [v] }
        components.queryItems = keep.isEmpty ? nil : keep
        var path = components.percentEncodedPath.lowercased()
        while path.hasSuffix("/") { path.removeLast() }
        let query = components.percentEncodedQuery.map { "?" + $0 } ?? ""
        return host + path + query
    }
}

/// Response of an oEmbed endpoint (only the fields NutiFit uses).
public struct OEmbedResponse: Decodable, Hashable, Sendable {
    public var title: String?
    public var authorName: String?
    public var authorURL: String?
    public var providerName: String?

    enum CodingKeys: String, CodingKey {
        case title
        case authorName = "author_name"
        case authorURL = "author_url"
        case providerName = "provider_name"
    }

    public static func decode(_ data: Data) -> OEmbedResponse? {
        try? JSONDecoder().decode(OEmbedResponse.self, from: data)
    }
}

/// Turns what is publicly available about a social post (oEmbed title/caption,
/// page metadata) into recipe drafts, and explains what is missing.
public enum SocialPostImporter {

    public struct Input: Sendable {
        public var url: URL
        public var platform: SourcePlatform
        public var oEmbed: OEmbedResponse?
        /// Public page HTML, if the platform served it without login.
        public var html: String?

        public init(url: URL, platform: SourcePlatform, oEmbed: OEmbedResponse? = nil, html: String? = nil) {
            self.url = url
            self.platform = platform
            self.oEmbed = oEmbed
            self.html = html
        }
    }

    public struct Output: Sendable {
        public var drafts: [RecipeDraft]
        /// True when nothing usable could be read; the UI offers "Paste text" / manual entry.
        public var isRestricted: Bool
        public var notices: [String]
    }

    public static func importPost(_ input: Input) -> Output {
        let meta = input.html.map(HTMLUtilities.metaTags(in:)) ?? [:]
        let pageDescription = meta["og:description"] ?? meta["description"] ?? meta["twitter:description"]
        let pageTitle = meta["og:title"] ?? meta["twitter:title"] ?? input.html.flatMap(HTMLUtilities.title(in:))

        // Text candidates, richest first. TikTok's oEmbed title is the full caption.
        var texts: [String] = []
        if input.platform == .tiktok, let caption = input.oEmbed?.title { texts.append(caption) }
        if let pageDescription { texts.append(pageDescription) }
        if input.platform != .tiktok, let title = input.oEmbed?.title { texts.append(title) }

        let author = input.oEmbed?.authorName
        let source = RecipeSource(platform: input.platform, url: input.url.absoluteString, name: input.platform.label, author: author)
        let title = input.oEmbed?.title.map(firstLine) ?? pageTitle.map(firstLine)

        // Some posts embed schema.org markup too (rare, but cheap to check).
        if let html = input.html {
            var structured = SchemaOrgRecipeExtractor.extract(fromHTML: html, pageURL: input.url, platform: input.platform)
            if !structured.isEmpty {
                for i in structured.indices where structured[i].content.source.name == nil {
                    structured[i].content.source.name = input.platform.label
                }
                return Output(drafts: structured, isRestricted: false, notices: [])
            }
        }

        for text in texts {
            let drafts = PlainTextRecipeParser().parse(text, source: source, fallbackTitle: nil)
            if let first = drafts.first, first.hasRecipeData {
                var result = drafts
                for i in result.indices where result[i].content.title.isEmpty {
                    result[i].content.title = title ?? ""
                }
                var notices: [String] = []
                if input.platform == .youtube, text == pageDescription {
                    notices.append("YouTube only shares a shortened description publicly. Check that no ingredients are missing.")
                }
                result[0].notices += notices
                return Output(drafts: result, isRestricted: false, notices: notices)
            }
        }

        // Nothing recipe-like: still return a draft with what we know, flagged restricted.
        var content = RecipeContent(title: title ?? "", source: source)
        if let description = texts.first { content.summary = description }
        let notice: String
        switch input.platform {
        case .instagram:
            notice = "Instagram doesn’t make this post’s caption available to other apps. Open the post, copy the caption and use “Paste Text”, or enter the recipe manually."
        case .tiktok:
            notice = "The public caption of this TikTok doesn’t contain a recipe NutiFit can read. Paste the recipe text or enter it manually."
        case .youtube:
            notice = "The public description of this video doesn’t include the recipe. Paste the full description (from the YouTube app) or enter it manually."
        default:
            notice = "No recipe information could be read from this page. Paste the recipe text or enter it manually."
        }
        let draft = RecipeDraft(content: content, notices: [notice])
        return Output(drafts: [draft], isRestricted: true, notices: [notice])
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.components(separatedBy: .newlines).first ?? text
        // Captions often start with the title followed by hashtags.
        let withoutTags = line.components(separatedBy: " #").first ?? line
        return String(withoutTags.prefix(100)).trimmingCharacters(in: .whitespaces)
    }
}
