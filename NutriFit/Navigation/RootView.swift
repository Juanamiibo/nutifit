import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Decides what the app shows: first-run setup, or the tabs of the active profile.
///
/// The tab content is rebuilt from scratch (`.id`) whenever the active profile
/// changes, so no screen can keep showing data of the previous profile.
struct RootView: View {
    @Environment(ProfileSession.self) private var session
    @Environment(SharedLibraryController.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: [SortDescriptor(\Profile.createdAt), SortDescriptor(\Profile.name)])
    private var profiles: [Profile]
    @State private var selectedTab: AppTab = .home

    var body: some View {
        Group {
            if let activeProfile {
                MainTabView(profile: activeProfile, selection: $selectedTab)
                    .id(activeProfile.id)
            } else if profiles.isEmpty {
                ProfileSetupView()
            } else {
                // Momentary: `reconcile` is about to pick an existing profile.
                ProgressView()
            }
        }
        .onChange(of: profiles.map(\.id), initial: true) { _, ids in
            session.reconcile(withExisting: ids)
        }
        // Exchange recipe changes with the shared folder whenever NutriFit opens.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                library.sync(context: context)
            }
        }
    }

    private var activeProfile: Profile? {
        profiles.first { $0.id == session.activeProfileID }
    }
}
