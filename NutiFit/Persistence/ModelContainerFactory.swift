import Foundation
import SwiftData
import os

/// How private data is being stored in this run of the app.
enum PrivateStorageMode: Equatable {
    /// Private store mirrored to the user's own iCloud private database (automatic backup).
    case iCloudBackup
    /// Private store on this iPhone only (backup disabled, iCloud unavailable, or local-only build).
    case localOnly(reason: String)
    /// Unit tests / previews.
    case inMemory
}

/// Builds the SwiftData container with two separate stores:
///
/// | Store           | Models                                   | CloudKit                                   |
/// |-----------------|------------------------------------------|--------------------------------------------|
/// | `Private.store` | Profile, DiaryEntry, WaterEntry, …       | `.private(iCloud.<id>)` mirroring (backup) |
/// | `Library.store` | Recipe, CachedFood                       | none — synced by `LibrarySyncEngine`       |
///
/// Keeping them in separate stores (and separate CloudKit containers) is what
/// guarantees that sharing the library can never expose a diary.
enum ModelContainerFactory {
    private static let logger = Logger(subsystem: "NutiFit", category: "Persistence")

    static let privateModels: [any PersistentModel.Type] = [
        Profile.self, DiaryEntry.self, WaterEntry.self, CustomMeal.self, CustomFood.self, FavoriteRecipe.self, CreatorProfile.self
    ]
    static let libraryModels: [any PersistentModel.Type] = [Recipe.self, CachedFood.self]

    static var fullSchema: Schema { Schema(privateModels + libraryModels) }

    static func make(configuration: AppConfiguration) -> (container: ModelContainer, mode: PrivateStorageMode) {
        if configuration.isRunningTests {
            return ((try? makeInMemory()) ?? fatalContainer(), .inMemory)
        }

        let directory = storeDirectory()
        let privateURL = directory.appending(path: "Private.store")
        let libraryURL = directory.appending(path: "Library.store")

        let libraryConfig = ModelConfiguration(
            "Library",
            schema: Schema(libraryModels),
            url: libraryURL,
            cloudKitDatabase: .none
        )

        if configuration.cloudKitEnabled, configuration.privateBackupEnabled, let containerID = configuration.privateContainerID {
            let privateConfig = ModelConfiguration(
                "Private",
                schema: Schema(privateModels),
                url: privateURL,
                cloudKitDatabase: .private(containerID)
            )
            do {
                let container = try ModelContainer(for: fullSchema, configurations: [privateConfig, libraryConfig])
                return (container, .iCloudBackup)
            } catch {
                logger.error("CloudKit-backed private store failed, falling back to local: \(error.localizedDescription, privacy: .public)")
            }
        }

        let reason: String
        if !configuration.cloudKitEnabled {
            reason = "This build has iCloud disabled."
        } else if !configuration.privateBackupEnabled {
            reason = "iCloud backup of private data is turned off."
        } else {
            reason = "iCloud could not be used for private data. It is stored on this iPhone only."
        }
        let localPrivate = ModelConfiguration("Private", schema: Schema(privateModels), url: privateURL, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: fullSchema, configurations: [localPrivate, libraryConfig])
            return (container, .localOnly(reason: reason))
        } catch {
            // The stores could not be opened at all (e.g. disk full). Keep the app usable
            // for this session and tell the user nothing will be saved.
            logger.fault("Could not open stores: \(error.localizedDescription, privacy: .public)")
            return ((try? makeInMemory()) ?? fatalContainer(), .localOnly(reason: "Storage could not be opened: \(error.localizedDescription). Changes will not be saved."))
        }
    }

    /// Throwaway container with the same two-store layout (tests, previews).
    /// Uses unique temporary files rather than `isStoredInMemoryOnly`, because two
    /// in-memory configurations would share the same `/dev/null` URL.
    static func makeInMemory() throws -> ModelContainer {
        let directory = URL.temporaryDirectory.appending(path: "NutiFit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let privateConfig = ModelConfiguration("Private", schema: Schema(privateModels), url: directory.appending(path: "Private.store"), cloudKitDatabase: .none)
        let libraryConfig = ModelConfiguration("Library", schema: Schema(libraryModels), url: directory.appending(path: "Library.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: fullSchema, configurations: [privateConfig, libraryConfig])
    }

    /// Application Support/NutiFit, protected until first unlock and excluded from
    /// nothing: iOS device backups include it as an additional safety net.
    static func storeDirectory() -> URL {
        let directory = URL.applicationSupportDirectory.appending(path: "NutiFit", directoryHint: .isDirectory)
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true,
                                             attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return directory
    }

    private static func fatalContainer() -> ModelContainer {
        // Only reachable if even an in-memory store cannot be created — a programming error.
        fatalError("Unable to create any SwiftData container")
    }
}
