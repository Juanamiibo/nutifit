import Foundation
import SwiftData
import NutriFitCore
import NutriFitData

/// Opens the local stores when the app starts.
///
/// If the stores cannot be opened the app shows `StartupErrorView` instead of
/// crashing, and never deletes or recreates the existing files.
enum AppLaunch {
    case ready(ModelContainer, ProfileSession)
    case failed(details: String)

    /// Launch argument used by UI tests: in-memory stores and a throwaway
    /// settings domain, so tests never see or change real data.
    static let uiTestingArgument = "-NutriFitUITesting"

    @MainActor
    static func start(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppLaunch {
        let isUITesting = arguments.contains(uiTestingArgument)
        do {
            let location: PersistenceController.StorageLocation = isUITesting
                ? .inMemory
                : .onDisk(directory: try PersistenceController.defaultStoreDirectory())
            let container = try PersistenceController.makeContainer(location: location)
            // Recipes saved by earlier versions get meal tags and preparation method.
            _ = try? RecipeStore(context: container.mainContext).migrateLegacyFields()
            return .ready(container, makeSession(isUITesting: isUITesting))
        } catch {
            return .failed(details: String(describing: error))
        }
    }

    @MainActor
    private static func makeSession(isUITesting: Bool) -> ProfileSession {
        guard isUITesting else {
            return ProfileSession()
        }
        let suite = "NutriFit.UITesting"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return ProfileSession(defaults: defaults)
    }

    /// Device settings (shared folder, device ID). UI tests use a throwaway domain.
    static func deviceSettings(arguments: [String] = ProcessInfo.processInfo.arguments) -> UserDefaults {
        guard arguments.contains(uiTestingArgument) else { return .standard }
        let suite = "NutriFit.UITesting.Device"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }
}
