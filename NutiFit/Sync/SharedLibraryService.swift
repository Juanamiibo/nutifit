import Foundation
import SwiftData
import Observation
import os

/// Main-actor facade over `SharedLibrarySyncEngine`: remembers the shared folder,
/// schedules syncs and publishes the status shown in Profile → Shared Library.
///
/// The library is always shared: once both iPhones point to the same folder, every
/// recipe either of you creates, edits or deletes reaches the other iPhone.
@MainActor
@Observable
final class SharedLibraryService: LibrarySyncing {

    enum Phase: Equatable {
        case notConnected
        case idle
        case syncing
        case failed(String)

        var label: String {
            switch self {
            case .notConnected: return "Not connected"
            case .idle: return "Up to date"
            case .syncing: return "Syncing…"
            case .failed: return "Needs attention"
            }
        }

        var systemImage: String {
            switch self {
            case .notConnected: return "folder.badge.questionmark"
            case .idle: return "checkmark.circle"
            case .syncing: return "arrow.triangle.2.circlepath"
            case .failed: return "exclamationmark.triangle"
            }
        }
    }

    private(set) var phase: Phase = .notConnected
    private(set) var folderName: String?
    private(set) var lastReport: SharedLibrarySyncEngine.Report?
    private(set) var lastSyncDate: Date?

    var isConnected: Bool { folderName != nil }

    private let modelContainer: ModelContainer
    private let deviceID: String
    private let isEnabled: Bool
    private var engine: SharedLibrarySyncEngine?
    private var isSyncing = false
    private var syncAgainAfterCurrent = false
    private var debounceTask: Task<Void, Never>?
    private var autoSyncTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "NutiFit", category: "SharedLibraryService")

    static let bookmarkKey = "library.folderBookmark"
    static let folderNameKey = "library.folderName"
    static let autoSyncInterval: Duration = .seconds(30)

    init(modelContainer: ModelContainer, deviceID: String, isEnabled: Bool = true) {
        self.modelContainer = modelContainer
        self.deviceID = deviceID
        self.isEnabled = isEnabled
        if isEnabled, UserDefaults.standard.data(forKey: Self.bookmarkKey) != nil {
            folderName = UserDefaults.standard.string(forKey: Self.folderNameKey)
            phase = .idle
        }
    }

    /// The folder URL, when connected (used to keep the backup out of it).
    var folderURL: URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        return try? FolderAccess.resolve(bookmark).url
    }

    // MARK: Connecting

    /// Connects the folder chosen in Files and runs the first sync, which uploads
    /// this iPhone's recipes and downloads the other iPhone's.
    func connect(to url: URL, backupFolder: URL?) async throws {
        if let backupFolder, FolderAccess.url(backupFolder, isInside: url) || FolderAccess.url(url, isInside: backupFolder) {
            throw AppError.validation("The shared library and the private backup must be different folders, so your diary is never shared. Choose another folder.")
        }
        let bookmark = try FolderAccess.makeBookmark(for: url)
        let previous = UserDefaults.standard.data(forKey: Self.bookmarkKey)
        let previousName = UserDefaults.standard.string(forKey: Self.folderNameKey)
        UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: Self.folderNameKey)
        folderName = url.lastPathComponent
        phase = .idle
        await syncNow()
        if case .failed(let message) = phase {
            // Couldn't use this folder: restore the previous connection.
            if let previous {
                UserDefaults.standard.set(previous, forKey: Self.bookmarkKey)
                UserDefaults.standard.set(previousName, forKey: Self.folderNameKey)
                folderName = previousName
                phase = .idle
            } else {
                disconnect()
            }
            throw AppError.sharedFolder(message)
        }
    }

    /// Stops syncing. Recipes stay on this iPhone and in the folder.
    func disconnect() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.folderNameKey)
        folderName = nil
        phase = .notConnected
        stopAutoSync()
    }

    // MARK: Syncing

    func libraryChanged() {
        guard isEnabled, isConnected else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Syncs on app activation and then periodically while the app is open.
    func startAutoSync() {
        guard isEnabled, isConnected, autoSyncTask == nil else { return }
        autoSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncNow()
                try? await Task.sleep(for: Self.autoSyncInterval)
            }
        }
    }

    func stopAutoSync() {
        autoSyncTask?.cancel()
        autoSyncTask = nil
    }

    func syncNow() async {
        guard isEnabled, let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        if isSyncing {
            syncAgainAfterCurrent = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        repeat {
            syncAgainAfterCurrent = false
            phase = .syncing
            do {
                let resolved = try FolderAccess.resolve(bookmark)
                if let refreshed = resolved.refreshedBookmark {
                    UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey)
                }
                let engine = await currentEngine()
                let report = try await engine.sync(folder: resolved.url)
                lastReport = report
                lastSyncDate = report.date
                phase = .idle
            } catch {
                logger.error("Library sync failed: \(error.localizedDescription, privacy: .public)")
                phase = .failed(AppError.from(error).localizedDescription)
            }
        } while syncAgainAfterCurrent
    }

    /// Created off the main thread so the engine's ModelContext and file I/O don't block the UI.
    private func currentEngine() async -> SharedLibrarySyncEngine {
        if let engine { return engine }
        let container = modelContainer, deviceID = deviceID
        let created = await Task.detached { SharedLibrarySyncEngine(modelContainer: container, deviceID: deviceID) }.value
        engine = created
        return created
    }
}
