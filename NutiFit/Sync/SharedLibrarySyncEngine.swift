import Foundation
import SwiftData
import os

/// Synchronises the recipe library with a shared folder (normally an iCloud Drive
/// folder shared between the two Apple IDs).
///
/// Folder layout (see `LibraryFolderLayout`):
/// ```
/// <shared folder>/NutiFit Library.json
/// <shared folder>/devices/<installation id>/<recipe id>.json
/// ```
/// This iPhone only ever writes inside its own `devices/<id>` folder, so iCloud Drive
/// never sees two devices writing the same file. Merging (who wins, conflict copies,
/// deletions) is done by `LibrarySyncPlanner` in NutiFitCore, which is deterministic:
/// both iPhones reach the same result.
///
/// Offline: everything is local first. Files written while offline are uploaded by
/// iCloud Drive when the connection returns; files not yet downloaded are requested
/// and read in a later pass.
///
/// Only `Recipe` and `RecipeTombstone` (library store) are touched — never private data.
actor SharedLibrarySyncEngine: ModelActor {
    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer
    let deviceID: String
    private let logger = Logger(subsystem: "NutiFit", category: "SharedLibrary")
    /// Decoded files by path, reused while the modification date is unchanged.
    private var fileCache: [String: (modified: Date, version: RecipeVersion)] = [:]

    struct Report: Sendable, Equatable {
        var date: Date
        var appliedLocally: Int
        var written: Int
        var conflictsResolved: Int
        /// Files iCloud Drive is still downloading (read in a later pass).
        var pendingDownloads: Int
        var unreadableFiles: Int
        var devicesSeen: Int
    }

    init(modelContainer: ModelContainer, deviceID: String) {
        self.modelContainer = modelContainer
        self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.deviceID = deviceID
    }

    /// One complete sync pass. Safe to call repeatedly; does nothing when already in sync.
    func sync(folder: URL) throws -> Report {
        try FolderAccess.withAccess(to: folder) {
            try prepareLayout(in: folder)
            let scan = try scan(folder)
            let plan = LibrarySyncPlanner.plan(local: localVersions(), folder: scan.versions)

            for version in plan.applyLocally { apply(version) }
            if modelContext.hasChanges { try modelContext.save() }

            let ownFolder = ownDirectory(in: folder)
            for version in plan.writeToOwnFolder {
                let url = ownFolder.appending(path: LibraryFolderLayout.recipeFileName(for: version.id))
                try FolderAccess.write(try LibraryRecipeFile(recipe: version).encoded(), to: url)
            }
            if !plan.isEmpty {
                logger.info("Sync: applied \(plan.applyLocally.count), wrote \(plan.writeToOwnFolder.count)")
            }
            return Report(
                date: Date(),
                appliedLocally: plan.applyLocally.count,
                written: plan.writeToOwnFolder.count,
                conflictsResolved: plan.conflictsResolved,
                pendingDownloads: scan.pendingDownloads,
                unreadableFiles: scan.unreadable,
                devicesSeen: scan.versions.count
            )
        }
    }

    // MARK: Folder

    private func ownDirectory(in folder: URL) -> URL {
        folder.appending(path: LibraryFolderLayout.devicesDirectory, directoryHint: .isDirectory)
            .appending(path: deviceID, directoryHint: .isDirectory)
    }

    private func prepareLayout(in folder: URL) throws {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: ownDirectory(in: folder), withIntermediateDirectories: true)
        } catch {
            throw FolderAccess.FolderError.notWritable(folder.lastPathComponent)
        }
        let marker = folder.appending(path: LibraryFolderLayout.markerFileName)
        if !fileManager.fileExists(atPath: marker.path) {
            let info = ["app": "NutiFit", "purpose": "Shared recipe library. Don't edit these files by hand.", "format": "1"]
            try? FolderAccess.write(try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]), to: marker)
        }
    }

    private func scan(_ folder: URL) throws -> (versions: [String: [UUID: RecipeVersion]], pendingDownloads: Int, unreadable: Int) {
        let fileManager = FileManager.default
        let devicesURL = folder.appending(path: LibraryFolderLayout.devicesDirectory, directoryHint: .isDirectory)
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        var versions: [String: [UUID: RecipeVersion]] = [:]
        var pending = 0, unreadable = 0

        let deviceFolders = try fileManager.contentsOfDirectory(at: devicesURL, includingPropertiesForKeys: keys, options: [])
        for deviceFolder in deviceFolders where LibraryFolderLayout.isDeviceDirectory(deviceFolder.lastPathComponent) {
            guard (try? deviceFolder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            let device = deviceFolder.lastPathComponent
            var deviceVersions: [UUID: RecipeVersion] = [:]
            let files = (try? fileManager.contentsOfDirectory(at: deviceFolder, includingPropertiesForKeys: keys, options: [])) ?? []
            for file in files {
                guard let parsed = LibraryFolderLayout.recipeID(fromFileName: file.lastPathComponent) else { continue }
                if parsed.isPlaceholder {
                    let real = deviceFolder.appending(path: LibraryFolderLayout.recipeFileName(for: parsed.id))
                    try? fileManager.startDownloadingUbiquitousItem(at: real)
                    pending += 1
                    continue
                }
                guard FolderAccess.isReadableNow(file) else { pending += 1; continue }
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if let cached = fileCache[file.path], cached.modified == modified {
                    deviceVersions[parsed.id] = cached.version
                    continue
                }
                do {
                    let version = try LibraryRecipeFile.decode(FolderAccess.read(file)).recipe
                    guard version.id == parsed.id else { unreadable += 1; continue }
                    deviceVersions[parsed.id] = version
                    fileCache[file.path] = (modified, version)
                } catch {
                    // Corrupt, partially downloaded, or from a newer NutiFit: skip, retry next pass.
                    unreadable += 1
                    logger.error("Unreadable library file \(file.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            versions[device] = deviceVersions
        }
        return (versions, pending, unreadable)
    }

    // MARK: Local store

    private func localVersions() -> [UUID: RecipeVersion] {
        var result: [UUID: RecipeVersion] = [:]
        for tombstone in (try? modelContext.fetch(FetchDescriptor<RecipeTombstone>())) ?? [] {
            if let version = tombstone.version { result[version.id] = version }
        }
        for recipe in (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? [] {
            result[recipe.id] = recipe.version
        }
        return result
    }

    private func apply(_ version: RecipeVersion) {
        let id = version.id
        var recipeDescriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == id })
        recipeDescriptor.fetchLimit = 1
        let existingRecipe = try? modelContext.fetch(recipeDescriptor).first
        let tombstones = (try? modelContext.fetch(FetchDescriptor<RecipeTombstone>(predicate: #Predicate { $0.recipeID == id }))) ?? []

        if version.isDeleted {
            if let existingRecipe { modelContext.delete(existingRecipe) }
            for tombstone in tombstones { modelContext.delete(tombstone) }
            modelContext.insert(RecipeTombstone(version: version))
        } else {
            for tombstone in tombstones { modelContext.delete(tombstone) }
            if let existingRecipe {
                existingRecipe.apply(version)
            } else {
                modelContext.insert(Recipe(version: version))
            }
        }
    }
}
