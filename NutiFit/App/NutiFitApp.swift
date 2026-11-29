import SwiftUI
import SwiftData

@main
struct NutiFitApp: App {
    private let environment = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment.session)
                .environment(environment.errors)
                .environment(environment.library)
                .environment(environment.backup)
                .environment(environment.services)
                .errorAlert(environment.errors)
        }
        .modelContainer(environment.container)
    }
}
