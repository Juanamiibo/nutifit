import Foundation

/// Build- and user-level configuration, read once at launch.
struct AppConfiguration {
    /// iCloud enabled in this build (`NUTIFIT_CLOUDKIT_ENABLED` in NutiFit.xcconfig).
    var cloudKitEnabled: Bool
    var privateContainerID: String?
    var libraryContainerID: String?
    /// User preference (Profile → iCloud): back up private data to the user's own iCloud.
    var privateBackupEnabled: Bool
    var isRunningTests: Bool
    var appVersion: String
    var buildNumber: String

    static let privateBackupKey = "settings.privateICloudBackup"

    static func load(bundle: Bundle = .main, defaults: UserDefaults = .standard) -> AppConfiguration {
        let info = bundle.infoDictionary ?? [:]
        func string(_ key: String) -> String? {
            guard let value = info[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            // Unexpanded build settings mean the project is misconfigured.
            return trimmed.isEmpty || trimmed.contains("$(") ? nil : trimmed
        }
        let enabledFlag = string("NutiFitCloudKitEnabled")?.uppercased()
        let privateID = string("NutiFitPrivateCloudKitContainer")
        let libraryID = string("NutiFitLibraryCloudKitContainer")
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return AppConfiguration(
            cloudKitEnabled: (enabledFlag == "YES" || enabledFlag == "TRUE") && privateID != nil && libraryID != nil && !isTesting,
            privateContainerID: privateID,
            libraryContainerID: libraryID,
            privateBackupEnabled: defaults.object(forKey: privateBackupKey) as? Bool ?? true,
            isRunningTests: isTesting,
            appVersion: info["CFBundleShortVersionString"] as? String ?? "1.0",
            buildNumber: info["CFBundleVersion"] as? String ?? "1"
        )
    }

    /// An anonymous identifier for this installation, used only to break ties in
    /// sync conflict resolution. Not linked to the user or device hardware.
    static var installationID: String {
        let key = "sync.installationID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }
}
