import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case home, recipes, diary, profile
}

/// Four-tab shell. Every tab receives the active profile; `.id(profile.id)` rebuilds
/// the whole tree when the profile changes, so no state from the previous profile
/// (scroll position, selections, cached queries) can leak into the new one.
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ProfileSession.self) private var session
    @Environment(AppServices.self) private var services
    @Environment(SharedLibraryService.self) private var library
    @Environment(PrivateBackupService.self) private var backup
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @State private var tab: AppTab = .home
    @State private var showingLibrarySetup = false
    @AppStorage("library.setupPromptShown") private var librarySetupPromptShown = false

    var body: some View {
        Group {
            if let profile = session.resolve(in: profiles) {
                TabView(selection: $tab) {
                    Tab("Home", systemImage: "heart.text.square.fill", value: AppTab.home) {
                        HomeView(profile: profile)
                    }
                    Tab("Recipes", systemImage: "book.fill", value: AppTab.recipes) {
                        RecipesView(profile: profile)
                    }
                    Tab("Diary", systemImage: "calendar", value: AppTab.diary) {
                        DiaryView(profile: profile)
                    }
                    Tab("Profile", systemImage: "person.crop.circle.fill", value: AppTab.profile) {
                        ProfileView(profile: profile)
                    }
                }
                .id(profile.id)
                .task(id: profile.id) {
                    if session.activeProfileID != profile.id { session.activate(profile.id) }
                    services.refreshNotifications(profile: profile, context: context)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        services.refreshNotifications(profile: profile, context: context)
                        library.startAutoSync()
                        backup.backUpIfNeeded(context: context, maximumAge: 12 * 3600)
                        if !library.isConnected && !librarySetupPromptShown {
                            librarySetupPromptShown = true
                            showingLibrarySetup = true
                        }
                    case .background:
                        services.refreshNotifications(profile: profile, context: context)
                        library.stopAutoSync()
                        Task { await library.syncNow() }
                        backup.backUpIfNeeded(context: context, maximumAge: 10 * 60)
                    default:
                        break
                    }
                }
                .sheet(isPresented: $showingLibrarySetup) {
                    NavigationStack {
                        SharedLibraryView()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(library.isConnected ? "Done" : "Later") { showingLibrarySetup = false }
                                }
                            }
                    }
                }
            } else {
                OnboardingView()
            }
        }
        .animation(.default, value: profiles.count)
    }
}

/// First launch: create the first profile. The second is added later from Profile.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(ProfileSession.self) private var session
    @Environment(ErrorCenter.self) private var errors
    @State private var name = ""
    @State private var goal: NutritionGoal = .maintenance

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "leaf.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                        Text("Welcome to NutiFit")
                            .font(.largeTitle.bold())
                        Text("Recipes, meals and nutrition for two. Create your profile to start; a second profile can be added later in Profile.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Name", text: $name)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                    Picker("Goal", selection: $goal) {
                        ForEach(NutritionGoal.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Your profile")
                } footer: {
                    Text("You can enter your own daily targets later. NutiFit never calculates or recommends them.")
                }
                Section {
                    Button("Create Profile") { create() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .frame(maxWidth: .infinity)
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func create() {
        errors.attempt("Create profile") {
            let profile = try ProfileRepository(context: context).create(name: name, goal: goal)
            session.activate(profile.id)
        }
    }
}
