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
    /// Recipes created, edited or favourited here and not yet in the shared folder
    /// (recipes waiting for a conflict decision are left out).
    @Query(filter: #Predicate<Recipe> { $0.syncChanged == true && $0.syncConflictJSON == nil })
    private var unsentRecipes: [Recipe]
    /// Recipes deleted here whose deletion is not yet in the shared folder.
    @Query private var unsentDeletions: [DeletedRecipe]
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
        // Send recipe changes made on this iPhone right away (shortly after the
        // last change, so several quick edits go in one sync). A sync that sends
        // everything brings the count back to 0, so this does not loop.
        .task(id: unsentRecipes.count + unsentDeletions.count) {
            guard unsentRecipes.count + unsentDeletions.count > 0, library.isConfigured else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            library.sync(context: context)
        }
    }

    private var activeProfile: Profile? {
        profiles.first { $0.id == session.activeProfileID }
    }
}
