#if canImport(SwiftData)
import Foundation
import SwiftData

/// Builds the app's `ModelContainer`.
///
/// One container, two SQLite stores:
///
/// | Store           | Models                          | Shared with the other account |
/// |-----------------|---------------------------------|-------------------------------|
/// | `Library.store` | `Recipe`, `RecipeIngredient`, `DeletedRecipe` | Yes, via the shared folder |
/// | `Private.store` | `Profile`, `DiaryEntry`, `WaterEntry`, `PlannedMeal`, `ShoppingCheck` | Never |
///
/// Keeping them in separate files means the sharing and backup mechanisms added
/// later can work on the library without ever touching personal data.
/// CloudKit is explicitly disabled for now (`cloudKitDatabase: .none`).
public enum PersistenceController {
    public enum StorageLocation: Sendable {
        /// SQLite files in the given directory.
        case onDisk(directory: URL)
        /// Nothing is written to disk (tests and UI tests).
        case inMemory
    }

    public static let libraryStoreName = "Library"
    public static let privateStoreName = "Private"

    public static var libraryModels: [any PersistentModel.Type] {
        [Recipe.self, RecipeIngredient.self, DeletedRecipe.self]
    }

    public static var privateModels: [any PersistentModel.Type] {
        [Profile.self, DiaryEntry.self, WaterEntry.self, PlannedMeal.self, ShoppingCheck.self]
    }

    /// Creates the container. Throws instead of crashing so the app can show the
    /// problem to the user without touching the existing files.
    public static func makeContainer(location: StorageLocation) throws -> ModelContainer {
        let library: ModelConfiguration
        let personal: ModelConfiguration

        switch location {
        case .inMemory:
            library = ModelConfiguration(
                libraryStoreName,
                schema: Schema(libraryModels),
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            personal = ModelConfiguration(
                privateStoreName,
                schema: Schema(privateModels),
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        case .onDisk(let directory):
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            library = ModelConfiguration(
                libraryStoreName,
                schema: Schema(libraryModels),
                url: storeURL(named: libraryStoreName, in: directory),
                cloudKitDatabase: .none
            )
            personal = ModelConfiguration(
                privateStoreName,
                schema: Schema(privateModels),
                url: storeURL(named: privateStoreName, in: directory),
                cloudKitDatabase: .none
            )
        }

        return try ModelContainer(
            for: Schema(libraryModels + privateModels),
            configurations: [library, personal]
        )
    }

    /// `Application Support/NutriFit` inside the app sandbox. Included in the
    /// device's iCloud/computer backup by iOS.
    public static func defaultStoreDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appending(path: "NutriFit", directoryHint: .isDirectory)
    }

    public static func storeURL(named name: String, in directory: URL) -> URL {
        directory.appending(path: "\(name).store", directoryHint: .notDirectory)
    }
}
#endif
