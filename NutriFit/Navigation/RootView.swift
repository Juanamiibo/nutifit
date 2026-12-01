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
    }

    private var activeProfile: Profile? {
        profiles.first { $0.id == session.activeProfileID }
    }
}
