import Foundation

/// File access helpers for folders the user picked in the Files app (iCloud Drive or
/// any other location). No entitlement is needed: access is granted by the user's
/// choice and kept with a security-scoped bookmark.
enum FolderAccess {

    enum FolderError: LocalizedError {
        case unavailable(String)
        case notWritable(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let name):
                return "The folder “\(name)” isn’t available. It may have been moved, renamed or unshared. Choose it again in Profile."
            case .notWritable(let name):
                return "NutiFit can’t write to “\(name)”. Check that you have permission to make changes in that folder."
            }
        }
    }

    // MARK: Bookmarks

    static func makeBookmark(for url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Resolves a stored bookmark. Returns a refreshed bookmark when the stored one is stale.
    static func resolve(_ bookmark: Data) throws -> (url: URL, refreshedBookmark: Data?) {
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        let refreshed = isStale ? try? makeBookmark(for: url) : nil
        return (url, refreshed)
    }

    /// Runs `work` while the security scope of `url` is open.
    static func withAccess<T>(to url: URL, _ work: () throws -> T) throws -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FolderError.unavailable(url.lastPathComponent)
        }
        return try work()
    }

    /// True when `inner` is `outer` or inside it.
    static func url(_ inner: URL, isInside outer: URL) -> Bool {
        let a = inner.standardizedFileURL.resolvingSymlinksInPath().path
        let b = outer.standardizedFileURL.resolvingSymlinksInPath().path
        return a == b || a.hasPrefix(b.hasSuffix("/") ? b : b + "/")
    }

    // MARK: Coordinated I/O (required for iCloud Drive and other file providers)

    static func read(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    static func write(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
            result = Result { try data.write(to: writeURL, options: .atomic) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// iCloud Drive may list files that are not downloaded yet. Returns true when the
    /// file can be read now; otherwise asks iCloud to download it for the next pass.
    static func isReadableNow(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
              let status = values.ubiquitousItemDownloadingStatus else {
            return true   // not an iCloud item (local folder or another provider)
        }
        if status == .notDownloaded {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return false
        }
        return true
    }
}
