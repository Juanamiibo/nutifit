import Foundation
import SwiftData
import Observation
import os

/// Automatic backup of PRIVATE data (profiles, diary, water, goals, favorites, custom
/// meals…) to a folder the user picks — e.g. "iCloud Drive/NutiFit Backup".
///
/// * Free: iCloud Drive's 5 GB free plan is plenty; no developer account needed.
/// * Private: the folder must not be the shared library folder (enforced).
/// * Automatic: written when the app goes to the background (at most every 10 min)
///   and when it becomes active if the last backup is older than 12 h.
/// * Restore adds missing items only; it never overwrites or deletes.
@MainActor
@Observable
final class PrivateBackupService {
    private(set) var folderName: String?
    private(set) var lastBackupDate: Date?
    private(set) var lastError: String?

    var isConfigured: Bool { folderName != nil }

    private let isEnabled: Bool
    private let logger = Logger(subsystem: "NutiFit", category: "Backup")
    static let bookmarkKey = "backup.folderBookmark"
    static let folderNameKey = "backup.folderName"
    static let lastBackupKey = "backup.lastDate"

    init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
        folderName = UserDefaults.standard.string(forKey: Self.folderNameKey)
        lastBackupDate = UserDefaults.standard.object(forKey: Self.lastBackupKey) as? Date
    }

    var folderURL: URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        return try? FolderAccess.resolve(bookmark).url
    }

    /// File name unique to this installation, so two iPhones can share one backup folder safely.
    static var fileName: String {
        "NutiFit Backup \(AppConfiguration.installationID.prefix(8)).json"
    }

    func setFolder(_ url: URL, libraryFolder: URL?, context: ModelContext) throws {
        if let libraryFolder, FolderAccess.url(url, isInside: libraryFolder) || FolderAccess.url(libraryFolder, isInside: url) {
            throw AppError.validation("Choose a folder outside the shared library. The backup contains your private diary and must not be shared.")
        }
        UserDefaults.standard.set(try FolderAccess.makeBookmark(for: url), forKey: Self.bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: Self.folderNameKey)
        folderName = url.lastPathComponent
        try backUpNow(context: context)
    }

    func removeFolder() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.folderNameKey)
        folderName = nil
    }

    func backUpNow(context: ModelContext) throws {
        guard isEnabled, let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        do {
            let resolved = try FolderAccess.resolve(bookmark)
            if let refreshed = resolved.refreshedBookmark { UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey) }
            let data = try PrivateBackup.make(from: context).encoded()
            try FolderAccess.withAccess(to: resolved.url) {
                try FolderAccess.write(data, to: resolved.url.appending(path: Self.fileName))
            }
            let now = Date()
            lastBackupDate = now
            lastError = nil
            UserDefaults.standard.set(now, forKey: Self.lastBackupKey)
        } catch {
            lastError = AppError.from(error).localizedDescription
            logger.error("Backup failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// Called on app lifecycle changes. Failures are kept in `lastError`, never alerted.
    func backUpIfNeeded(context: ModelContext, maximumAge: TimeInterval) {
        guard isConfigured else { return }
        if let lastBackupDate, Date().timeIntervalSince(lastBackupDate) < maximumAge { return }
        try? backUpNow(context: context)
    }

    func restore(from fileURL: URL, context: ModelContext) throws -> PrivateBackup.RestoreSummary {
        let data = try FolderAccess.withAccess(to: fileURL) { try FolderAccess.read(fileURL) }
        return try PrivateBackup.decode(data).restore(into: context)
    }
}
