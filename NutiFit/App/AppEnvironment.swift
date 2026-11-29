import Foundation
import SwiftData
import Observation

/// Services shared by the UI. Created once per launch by `AppEnvironment`.
@MainActor
@Observable
final class AppServices {
    let foodSearch = FoodSearchService()
    let importer = RecipeImportService()
    let notifications = NotificationScheduler()
    let connectivity = ConnectivityMonitor()
    let storageMode: PrivateStorageMode
    let configuration: AppConfiguration

    init(storageMode: PrivateStorageMode, configuration: AppConfiguration) {
        self.storageMode = storageMode
        self.configuration = configuration
    }

    /// Re-plans local notifications for the active profile (today's summary uses current totals).
    func refreshNotifications(profile: Profile?, context: ModelContext) {
        let today = profile.map { DiaryRepository(context: context).totals(profileID: $0.id, on: Date()) }
        Task { await notifications.refresh(for: profile, todaySummary: today) }
    }
}

/// The composition root: builds storage, sync and services exactly once.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let configuration: AppConfiguration
    let container: ModelContainer
    let session: ProfileSession
    let errors: ErrorCenter
    let sync: LibrarySyncService
    let services: AppServices

    private init() {
        let configuration = AppConfiguration.load()
        let storage = ModelContainerFactory.make(configuration: configuration)
        let errors = ErrorCenter()
        let sync = LibrarySyncService(modelContainer: storage.container, configuration: configuration, errors: errors)
        self.configuration = configuration
        self.container = storage.container
        self.errors = errors
        self.session = ProfileSession()
        self.sync = sync
        self.services = AppServices(storageMode: storage.mode, configuration: configuration)
        if !configuration.isRunningTests {
            sync.start()
        }
    }
}
