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
    let configuration: AppConfiguration
    /// Set when the stores could not be opened (shown in Profile → About).
    let storageWarning: String?

    init(configuration: AppConfiguration, storageWarning: String?) {
        self.configuration = configuration
        self.storageWarning = storageWarning
    }

    /// Re-plans local notifications for the active profile (today's summary uses current totals).
    func refreshNotifications(profile: Profile?, context: ModelContext) {
        let today = profile.map { DiaryRepository(context: context).totals(profileID: $0.id, on: Date()) }
        Task { await notifications.refresh(for: profile, todaySummary: today) }
    }
}

/// The composition root: builds storage, sync, backup and services exactly once.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let configuration: AppConfiguration
    let container: ModelContainer
    let session: ProfileSession
    let errors: ErrorCenter
    let library: SharedLibraryService
    let backup: PrivateBackupService
    let services: AppServices

    private init() {
        let configuration = AppConfiguration.load()
        let storage = ModelContainerFactory.make(configuration: configuration)
        let errors = ErrorCenter()
        self.configuration = configuration
        self.container = storage.container
        self.errors = errors
        self.session = ProfileSession()
        self.library = SharedLibraryService(modelContainer: storage.container, deviceID: AppConfiguration.installationID,
                                            isEnabled: !configuration.isRunningTests)
        self.backup = PrivateBackupService(isEnabled: !configuration.isRunningTests)
        self.services = AppServices(configuration: configuration, storageWarning: storage.warning)
    }
}
