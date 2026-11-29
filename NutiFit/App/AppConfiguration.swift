import Foundation

/// Build-level configuration, read once at launch.
struct AppConfiguration {
    var isRunningTests: Bool
    var appVersion: String
    var buildNumber: String

    static func load(bundle: Bundle = .main) -> AppConfiguration {
        let info = bundle.infoDictionary ?? [:]
        return AppConfiguration(
            isRunningTests: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
            appVersion: info["CFBundleShortVersionString"] as? String ?? "1.0",
            buildNumber: info["CFBundleVersion"] as? String ?? "1"
        )
    }

    /// An anonymous identifier for this installation. It names this iPhone's folder
    /// inside the shared library and breaks ties when merging edits. It is not linked
    /// to the user or the device hardware.
    static var installationID: String {
        let key = "sync.installationID"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }
}
