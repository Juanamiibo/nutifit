import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// The profile of this iPhone: name, goals and preferences, and deletion.
/// NutriFit uses one profile per iPhone (each person has their own phone).
struct ProfileView: View {
    let activeProfile: Profile

    @Environment(\.modelContext) private var context
    @Environment(ProfileSession.self) private var session
    @Query(sort: [SortDescriptor(\Profile.createdAt), SortDescriptor(\Profile.name)])
    private var profiles: [Profile]
    @State private var editorMode: ProfileEditorView.Mode?
    @State private var profilePendingDeletion: Profile?
    @State private var error: NutriFitError?
    @State private var isEditingGoals = false

    /// Goal, targets and preferences of the active profile.
    private var goalsSection: some View {
        let targets = activeProfile.targets
        func value(_ number: Double?, _ unit: String) -> String {
            number.map { "\(NumberInput.text($0)) \(unit)" } ?? "Not set"
        }
        let disliked = activeProfile.dislikedList
        return Section {
            LabeledContent("Goal", value: activeProfile.goal.displayName)
            LabeledContent("Calories", value: value(targets.energyKcal, "kcal"))
            LabeledContent("Protein", value: value(targets.protein, "g"))
            LabeledContent("Carbohydrates", value: value(targets.carbohydrates, "g"))
            LabeledContent("Fat", value: value(targets.fat, "g"))
            LabeledContent("Preferences", value: activeProfile.preferences.isEmpty ? "None" : activeProfile.preferences)
            LabeledContent("Foods I Don't Like", value: disliked.isEmpty ? "None" : "\(disliked.count)")
            Button {
                isEditingGoals = true
            } label: {
                Label("Edit Goals & Preferences", systemImage: "pencil")
            }
            .accessibilityIdentifier("editGoalsButton")
        } header: {
            Text("Goals & Preferences")
        } footer: {
            Text("Personal reference values that you enter; you can change them at any time.")
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    header
                } footer: {
                    Text("Your diary, goals and water records stay private on this iPhone. The recipe library is shared.")
                }

                goalsSection

                Section {
                    Toggle("Track Water", isOn: waterEnabled)
                        .accessibilityIdentifier("trackWaterToggle")
                    if activeProfile.waterTrackingEnabled {
                        Stepper("Daily Goal: \(Int(activeProfile.waterGoalMl).formatted()) ml", value: waterGoal, in: 250...6000, step: 250)
                    }
                } header: {
                    Text("Water")
                } footer: {
                    Text("Optional. Shown on Home and in the diary; never counted as calories.")
                }

                Section {
                    NavigationLink {
                        RemindersView(profile: activeProfile)
                    } label: {
                        Label("Reminders & Meal Times", systemImage: "bell")
                    }
                    .accessibilityIdentifier("remindersLink")
                }

                SharedLibrarySection()
                BackupSection(profile: activeProfile)

                // Only for iPhones that kept two profiles from an earlier version.
                if profiles.count > 1 {
                    Section {
                        ForEach(profiles) { profile in
                            row(for: profile)
                        }
                    } header: {
                        Text("Profiles on This iPhone")
                    } footer: {
                        Text("NutriFit now uses one profile per iPhone. Delete the one you don't use.")
                    }
                }

                Section {
                    Button("Delete Profile", role: .destructive) {
                        profilePendingDeletion = activeProfile
                    }
                    .accessibilityIdentifier("deleteProfileButton")
                }
            }
            .navigationTitle("Profile")
            .sheet(item: $editorMode) { mode in
                ProfileEditorView(mode: mode)
            }
            .sheet(isPresented: $isEditingGoals) {
                GoalsEditorView(profile: activeProfile)
            }
            .confirmationDialog(
                "Delete Profile?",
                isPresented: isConfirmingDeletion,
                titleVisibility: .visible,
                presenting: profilePendingDeletion
            ) { profile in
                Button("Delete \(profile.name)", role: .destructive) {
                    delete(profile)
                }
                Button("Cancel", role: .cancel) {}
            } message: { profile in
                Text("This permanently deletes \(profile.name)'s diary and water records on this iPhone. Shared recipes are not affected.")
            }
            .errorAlert($error)
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Text(initials(of: activeProfile.name))
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(.tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(activeProfile.name)
                    .font(.title3.weight(.semibold))
                Text("This iPhone")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Edit") {
                editorMode = .rename(activeProfile)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private func row(for profile: Profile) -> some View {
        Button {
            session.activate(profile.id)
        } label: {
            HStack {
                Text(profile.name)
                    .foregroundStyle(.primary)
                Spacer()
                if profile.id == activeProfile.id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Active")
                }
            }
        }
        .swipeActions {
            Button("Delete", role: .destructive) {
                profilePendingDeletion = profile
            }
            Button("Rename") {
                editorMode = .rename(profile)
            }
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                editorMode = .rename(profile)
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                profilePendingDeletion = profile
            }
        }
    }

    private var waterEnabled: Binding<Bool> {
        Binding(
            get: { activeProfile.waterTrackingEnabled },
            set: { saveWater(enabled: $0, goal: activeProfile.waterGoalMl) }
        )
    }

    private var waterGoal: Binding<Double> {
        Binding(
            get: { activeProfile.waterGoalMl },
            set: { saveWater(enabled: activeProfile.waterTrackingEnabled, goal: $0) }
        )
    }

    private func saveWater(enabled: Bool, goal: Double) {
        do {
            try ProfileStore(context: context).updateWater(activeProfile, enabled: enabled, goalMl: goal)
        } catch {
            self.error = NutriFitError(error, operation: "save the water settings")
        }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { profilePendingDeletion != nil },
            set: { if !$0 { profilePendingDeletion = nil } }
        )
    }

    private func delete(_ profile: Profile) {
        let wasActive = profile.id == session.activeProfileID
        // Move away from a profile before deleting it, so no screen is left
        // showing an object that no longer exists.
        if wasActive {
            if let next = profiles.first(where: { $0.id != profile.id }) {
                session.activate(next.id)
            } else {
                session.clear()
            }
        }
        do {
            try ProfileStore(context: context).delete(profile)
        } catch {
            if wasActive {
                session.activate(profile.id)
            }
            self.error = NutriFitError(error, operation: "delete the profile")
        }
    }

    private func initials(of name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}
