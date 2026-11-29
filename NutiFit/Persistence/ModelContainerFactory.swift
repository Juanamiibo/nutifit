import Foundation
import SwiftData
import os

/// Builds the SwiftData container with two separate stores:
///
/// | Store           | Models                                       | Leaves the iPhone…                                  |
/// |-----------------|----------------------------------------------|-----------------------------------------------------|
/// | `Private.store` | Profile, DiaryEntry, WaterEntry, CustomMeal… | only as a backup file in a folder YOU choose        |
/// | `Library.store` | Recipe, RecipeTombstone, CachedFood          | recipes, as files in the shared iCloud Drive folder |
///
/// Keeping them in separate stores is what guarantees that syncing the library can
/// never touch a diary: the sync engine only reads and writes `Library.store` models.
enum ModelContainerFactory {
    private static let logger = Logger(subsystem: "NutiFit", category: "Persistence")

    static let privateModels: [any PersistentModel.Type] = [
        Profile.self, DiaryEntry.self, WaterEntry.self, CustomMeal.self, CustomFood.self, FavoriteRecipe.self, CreatorProfile.self
    ]
    static let libraryModels: [any PersistentModel.Type] = [Recipe.self, RecipeTombstone.self, CachedFood.self]

    static var fullSchema: Schema { Schema(privateModels + libraryModels) }

    static func make(configuration: AppConfiguration) -> (container: ModelContainer, warning: String?) {
        if configuration.isRunningTests {
            return ((try? makeTemporary()) ?? fatalContainer(), nil)
        }
        let directory = storeDirectory()
        let privateConfig = ModelConfiguration("Private", schema: Schema(privateModels),
                                               url: directory.appending(path: "Private.store"), cloudKitDatabase: .none)
        let libraryConfig = ModelConfiguration("Library", schema: Schema(libraryModels),
                                               url: directory.appending(path: "Library.store"), cloudKitDatabase: .none)
        do {
            return (try ModelContainer(for: fullSchema, configurations: [privateConfig, libraryConfig]), nil)
        } catch {
            // The stores could not be opened (e.g. disk full). Keep the app usable for
            // this session and tell the user nothing will be saved.
            logger.fault("Could not open stores: \(error.localizedDescription, privacy: .public)")
            return ((try? makeTemporary()) ?? fatalContainer(),
                    "Storage could not be opened (\(error.localizedDescription)). Changes in this session will not be saved.")
        }
    }

    /// Throwaway container with the same two-store layout (tests, previews).
    /// Uses unique temporary files: two in-memory configurations would share `/dev/null`.
    static func makeTemporary() throws -> ModelContainer {
        let directory = URL.temporaryDirectory.appending(path: "NutiFit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let privateConfig = ModelConfiguration("Private", schema: Schema(privateModels), url: directory.appending(path: "Private.store"), cloudKitDatabase: .none)
        let libraryConfig = ModelConfiguration("Library", schema: Schema(libraryModels), url: directory.appending(path: "Library.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: fullSchema, configurations: [privateConfig, libraryConfig])
    }

    /// Application Support/NutiFit, protected until first unlock. Included in the
    /// iPhone's own iCloud/computer backups as an additional safety net.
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
        // Only reachable if even a temporary store cannot be created — a programming error.
        fatalError("Unable to create any SwiftData container")
    }
}
