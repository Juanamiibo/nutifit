import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

@main
struct NutriFitApp: App {
    private let launch: AppLaunch

    init() {
        launch = AppLaunch.start()
    }

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .ready(let container, let session):
                RootView()
                    .environment(session)
                    .modelContainer(container)
            case .failed(let details):
                StartupErrorView(details: details)
            }
        }
    }
}
