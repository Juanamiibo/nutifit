import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

@main
struct NutriFitApp: App {
    private let launch: AppLaunch
    @State private var library: SharedLibraryController

    init() {
        launch = AppLaunch.start()
        _library = State(initialValue: SharedLibraryController(defaults: AppLaunch.deviceSettings()))
    }

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .ready(let container, let session):
                RootView()
                    .environment(session)
                    .environment(library)
                    .modelContainer(container)
            case .failed(let details):
                StartupErrorView(details: details)
            }
        }
    }
}
