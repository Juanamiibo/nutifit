import Foundation
import Observation
import SwiftData
import NutriFitCore
import NutriFitData

/// The shared recipe library on this iPhone: which iCloud Drive folder it uses
/// and the state of the last sync. The folder is remembered with a security-scoped
/// bookmark (a device setting, never shared or backed up).
@MainActor
@Observable
final class SharedLibraryController {
    private(set) var folderName: String?
    private(set) var lastSync: Date?
    private(set) var lastReport: SyncReport?
    private(set) var isSyncing = false
    private(set) var lastError: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bookmarkKey = "NutriFit.sharedFolderBookmark"
    @ObservationIgnored private let deviceKey = "NutriFit.deviceID"
    @ObservationIgnored private let lastSyncKey = "NutriFit.lastSharedSync"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folderName = resolveFolder()?.lastPathComponent
        lastSync = defaults.object(forKey: lastSyncKey) as? Date
    }

    var isConfigured: Bool { folderName != nil }

    /// Stable identifier of this iPhone in the shared version vectors.
    var deviceID: String {
        if let id = defaults.string(forKey: deviceKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: deviceKey)
        return id
    }

    /// Remembers the folder chosen in the document picker.
    func useFolder(_ url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: bookmarkKey)
            folderName = url.lastPathComponent
            lastError = nil
        } catch {
            throw NutriFitError(error, operation: "remember the shared folder")
        }
    }

    /// Stops sharing on this iPhone. Local recipes stay; nothing is deleted.
    func stopSharing() {
        defaults.removeObject(forKey: bookmarkKey)
        folderName = nil
        lastReport = nil
        lastError = nil
    }

    /// Exchanges changes with the shared folder. Without a folder it does nothing.
    @discardableResult
    func sync(context: ModelContext) -> SyncReport? {
        guard !isSyncing, let folder = resolveFolder() else { return nil }
        isSyncing = true
        defer { isSyncing = false }
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        do {
            let report = try SharedLibrarySync(context: context, folder: folder, deviceID: deviceID).run()
            lastReport = report
            lastSync = Date()
            defaults.set(lastSync, forKey: lastSyncKey)
            lastError = nil
            return report
        } catch {
            // Show the cause, not only "Could not sync", so a problem can be fixed.
            let failure = NutriFitError(error, operation: "sync the shared library")
            var message = [failure.errorDescription, failure.recoverySuggestion].compactMap { $0 }.joined(separator: " ")
            if !accessing {
                message += " NutriFit may have lost permission to the folder: tap Change Folder… and choose it again."
            }
            lastError = message
            return nil
        }
    }

    func resolveConflict(_ recipe: Recipe, keepThisIPhone: Bool, context: ModelContext) throws {
        let folder = resolveFolder() ?? FileManager.default.temporaryDirectory
        try SharedLibrarySync(context: context, folder: folder, deviceID: deviceID).resolveConflict(recipe, keepThisIPhone: keepThisIPhone)
        sync(context: context)
    }

    private func resolveFolder() -> URL? {
        guard let bookmark = defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: bookmarkKey)
        }
        return url
    }
}

extension SyncReport {
    /// "2 new · 1 updated · 3 sent · 1 downloading"
    var summary: String {
        var parts: [String] = []
        if imported > 0 { parts.append("\(imported) new") }
        if updated > 0 { parts.append("\(updated) updated") }
        if exported > 0 { parts.append("\(exported) sent") }
        if deleted > 0 { parts.append("\(deleted) deleted") }
        if pendingDownloads > 0 { parts.append("\(pendingDownloads) downloading from iCloud") }
        if unreadableFiles > 0 { parts.append("\(unreadableFiles) unreadable") }
        return parts.isEmpty ? "Up to date" : parts.joined(separator: " · ")
    }
}
