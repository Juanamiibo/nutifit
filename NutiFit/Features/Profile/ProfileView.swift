import SwiftUI
import SwiftData

struct ProfileView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(ProfileSession.self) private var session
    @Environment(ErrorCenter.self) private var errors
    @Environment(SharedLibraryService.self) private var library
    @Environment(PrivateBackupService.self) private var backup
    @Environment(AppServices.self) private var services
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @State private var showingAddProfile = false
    @State private var confirmDelete = false
    @State private var deleteConfirmationText = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text(profile.initials)
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(Color.accentColor.gradient, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name).font(.title3.bold())
                            Text(profile.goal.label).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    ForEach(profiles) { other in
                        Button {
                            switchTo(other)
                        } label: {
                            HStack {
                                Text(other.name).foregroundStyle(.primary)
                                Spacer()
                                if other.id == profile.id {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor).accessibilityLabel("Active")
                                }
                            }
                        }
                    }
                    if profiles.count < ProfileRepository.maximumProfiles {
                        Button { showingAddProfile = true } label: { Label("Add Profile", systemImage: "person.badge.plus") }
                    }
                } header: {
                    Text("Profiles")
                } footer: {
                    Text("Each profile has its own diary, history, goals, preferences and notifications. Recipes are shared.")
                }

                Section("Personal") {
                    NavigationLink { ProfileDetailsEditor(profile: profile) } label: {
                        Label("Name & Food Preferences", systemImage: "person.text.rectangle")
                    }
                    NavigationLink { GoalsEditorView(profile: profile) } label: {
                        Label("Goals & Targets", systemImage: "target")
                    }
                    NavigationLink { WaterSettingsView(profile: profile) } label: {
                        LabeledContent {
                            Text(profile.waterTrackingEnabled ? "On" : "Off")
                        } label: {
                            Label("Water Tracking", systemImage: "drop")
                        }
                    }
                    NavigationLink { NotificationSettingsView(profile: profile) } label: {
                        Label("Notifications", systemImage: "bell.badge")
                    }
                }

                Section("Sync & Backup") {
                    NavigationLink { SharedLibraryView() } label: {
                        LabeledContent {
                            Text(library.phase.label)
                        } label: {
                            Label("Shared Library", systemImage: library.phase.systemImage)
                        }
                    }
                    NavigationLink { BackupSettingsView() } label: {
                        LabeledContent {
                            Text(backup.isConfigured ? "On" : "Off")
                        } label: {
                            Label("Backup of Private Data", systemImage: "externaldrive.badge.checkmark")
                        }
                    }
                }

                Section("General") {
                    LabeledContent("Language", value: "English")
                    LabeledContent("Units", value: "Metric (g, ml, kcal)")
                    LabeledContent("Appearance", value: "Follows System")
                    NavigationLink { PrivacyView() } label: { Label("Privacy", systemImage: "hand.raised") }
                    NavigationLink { AboutView() } label: { Label("About NutiFit", systemImage: "info.circle") }
                }

                Section {
                    Button("Delete Profile “\(profile.name)”", role: .destructive) {
                        deleteConfirmationText = ""
                        confirmDelete = true
                    }
                } footer: {
                    Text("Deletes this profile’s diary, water log, goals, favorites and custom meals on this iPhone (the next backup won’t include them). Shared recipes are not affected.")
                }
            }
            .navigationTitle("Profile")
            .sheet(isPresented: $showingAddProfile) { AddProfileSheet() }
            .alert("Delete “\(profile.name)”?", isPresented: $confirmDelete) {
                TextField("Type the profile name", text: $deleteConfirmationText)
                Button("Delete", role: .destructive) { deleteProfile() }
                    .disabled(deleteConfirmationText.trimmingCharacters(in: .whitespaces) != profile.name)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All of this profile’s personal data will be permanently deleted. Type “\(profile.name)” to confirm.")
            }
        }
    }

    private func switchTo(_ other: Profile) {
        guard other.id != profile.id else { return }
        session.activate(other.id)
    }

    private func deleteProfile() {
        guard deleteConfirmationText.trimmingCharacters(in: .whitespaces) == profile.name else { return }
        let remaining = profiles.first { $0.id != profile.id }
        let toDelete = profile
        // Switch away first so the deleted profile's views are torn down before deletion.
        session.activate(remaining?.id)
        Task { @MainActor in
            let ok = errors.attempt("Delete profile") {
                try ProfileRepository(context: context).delete(toDelete)
            }
            if !ok { session.activate(toDelete.id) }
        }
    }
}

private struct AddProfileSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ProfileSession.self) private var session
    @Environment(ErrorCenter.self) private var errors
    @State private var name = ""
    @State private var goal: NutritionGoal = .maintenance
    @State private var switchNow = true

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Goal", selection: $goal) {
                    ForEach(NutritionGoal.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Switch to this profile", isOn: $switchNow)
            }
            .navigationTitle("New Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        var created: Profile?
                        let ok = errors.attempt("Create profile") {
                            created = try ProfileRepository(context: context).create(name: name, goal: goal)
                        }
                        if ok {
                            dismiss()
                            if switchNow, let created { session.activate(created.id) }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .errorAlert(errors)
        }
    }
}

// MARK: - Name & preferences

struct ProfileDetailsEditor: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(ErrorCenter.self) private var errors
    @State private var name: String
    @State private var preferences: [String]
    @State private var disliked: [String]
    @State private var newPreference = ""
    @State private var newDisliked = ""

    private let suggestedPreferences = ["Vegetarian", "Vegan", "Pescatarian", "Gluten-free", "Lactose-free", "Nut-free", "Halal", "Kosher", "Low sodium", "High protein"]

    init(profile: Profile) {
        self.profile = profile
        _name = State(initialValue: profile.name)
        _preferences = State(initialValue: profile.dietaryPreferences)
        _disliked = State(initialValue: profile.dislikedFoods)
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField("Name", text: $name)
            }
            Section {
                FlowLayout(spacing: 8) {
                    ForEach(Array(Set(suggestedPreferences + preferences)).sorted(), id: \.self) { item in
                        Chip(title: item, isSelected: preferences.contains(item)) {
                            if let index = preferences.firstIndex(of: item) { preferences.remove(at: index) } else { preferences.append(item) }
                        }
                    }
                }
                .padding(.vertical, 4)
                HStack {
                    TextField("Add your own", text: $newPreference)
                    Button("Add") {
                        let value = newPreference.trimmingCharacters(in: .whitespaces)
                        if !value.isEmpty && !preferences.contains(value) { preferences.append(value) }
                        newPreference = ""
                    }
                    .disabled(newPreference.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Food Preferences")
            } footer: {
                Text("For your reference. NutiFit doesn’t give dietary advice.")
            }
            Section {
                ForEach(disliked, id: \.self) { item in Text(item) }
                    .onDelete { disliked.remove(atOffsets: $0) }
                HStack {
                    TextField("e.g. mushrooms", text: $newDisliked)
                    Button("Add") {
                        let value = newDisliked.trimmingCharacters(in: .whitespaces)
                        if !value.isEmpty && !disliked.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) { disliked.append(value) }
                        newDisliked = ""
                    }
                    .disabled(newDisliked.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Foods I Don’t Like")
            } footer: {
                Text("Recipes containing these are marked in the library, and you can hide them with a filter.")
            }
        }
        .navigationTitle("Name & Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: save)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard trimmed != profile.name || preferences != profile.dietaryPreferences || disliked != profile.dislikedFoods else { return }
        errors.attempt("Save preferences") {
            profile.name = trimmed
            profile.dietaryPreferences = preferences
            profile.dislikedFoods = disliked
            try context.save()
        }
    }
}

// MARK: - Goals

struct GoalsEditorView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @State private var goal: NutritionGoal
    @State private var calories: Double?
    @State private var protein: Double?
    @State private var carbohydrates: Double?
    @State private var fat: Double?

    init(profile: Profile) {
        self.profile = profile
        _goal = State(initialValue: profile.goal)
        _calories = State(initialValue: profile.calorieTarget)
        _protein = State(initialValue: profile.proteinTarget)
        _carbohydrates = State(initialValue: profile.carbohydrateTarget)
        _fat = State(initialValue: profile.fatTarget)
    }

    var body: some View {
        Form {
            Section {
                Picker("Goal", selection: $goal) {
                    ForEach(NutritionGoal.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Goal")
            } footer: {
                Text("A label for your own reference. It doesn’t change any target.")
            }
            Section {
                DecimalField(title: "Daily Calories", value: $calories, unit: "kcal")
                DecimalField(title: "Daily Protein", value: $protein, unit: "g")
                DecimalField(title: "Daily Carbohydrates", value: $carbohydrates, unit: "g")
                DecimalField(title: "Daily Fat", value: $fat, unit: "g")
            } header: {
                Text("Daily Targets")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    TargetsDisclaimer()
                    Text("Leave a field empty to show progress without a target. If you are under 18, pregnant, or have a health condition, decide targets with a doctor or dietitian.")
                }
            }
        }
        .navigationTitle("Goals & Targets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let ok = errors.attempt("Save targets") {
                        try ProfileRepository(context: context).updateTargets(profile, goal: goal, calories: calories, protein: protein, carbohydrates: carbohydrates, fat: fat)
                    }
                    if ok { dismiss() }
                }
            }
        }
    }
}

// MARK: - Water

struct WaterSettingsView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(ErrorCenter.self) private var errors
    @State private var enabled: Bool
    @State private var target: Double?

    init(profile: Profile) {
        self.profile = profile
        _enabled = State(initialValue: profile.waterTrackingEnabled)
        _target = State(initialValue: profile.waterTargetMl)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Track water", isOn: $enabled)
                if enabled {
                    DecimalField(title: "Daily target", value: $target, unit: "ml", prompt: "Optional")
                }
            } footer: {
                Text("Optional. When off, water is hidden from Home and the Diary. Your previous entries are kept.")
            }
        }
        .navigationTitle("Water Tracking")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            errors.attempt("Save water settings") {
                if let target, !(0...20_000).contains(target) {
                    throw AppError.validation("The water target must be between 0 and 20,000 ml.")
                }
                profile.waterTrackingEnabled = enabled
                profile.waterTargetMl = (target ?? 0) > 0 ? target : nil
                try context.save()
            }
        }
    }
}
