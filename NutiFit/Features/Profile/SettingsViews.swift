import SwiftUI
import SwiftData
import UserNotifications
import UniformTypeIdentifiers

// MARK: - Notifications

/// Per-profile notification settings. Only the active profile's reminders are
/// scheduled on this iPhone; switching profile swaps them.
struct NotificationSettingsView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @State private var settings: NotificationSettings
    @State private var authorization: UNAuthorizationStatus = .notDetermined

    init(profile: Profile) {
        self.profile = profile
        _settings = State(initialValue: profile.notificationSettings)
    }

    var body: some View {
        Form {
            if authorization == .denied {
                Section {
                    Label("Notifications are turned off for NutiFit in Settings, so no reminders will be delivered.", systemImage: "bell.slash")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }

            Section {
                Toggle("Meal Reminders", isOn: enableBinding(\.mealRemindersEnabled))
                if settings.mealRemindersEnabled {
                    ForEach($settings.mealReminders) { $reminder in
                        HStack {
                            Toggle(reminder.meal.label, isOn: $reminder.isEnabled)
                            DatePicker("", selection: timeBinding($reminder.minutes), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .disabled(!reminder.isEnabled)
                        }
                    }
                }
            } footer: {
                Text("A reminder to log each meal at the time you choose.")
            }

            Section {
                Toggle("Water Reminders", isOn: enableBinding(\.waterRemindersEnabled))
                if settings.waterRemindersEnabled {
                    Picker("Every", selection: $settings.waterIntervalMinutes) {
                        ForEach([60, 90, 120, 180, 240], id: \.self) { Text(Formatting.minutes($0) ?? "").tag($0) }
                    }
                    DatePicker("From", selection: timeBinding($settings.waterStartMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: timeBinding($settings.waterEndMinutes), displayedComponents: .hourAndMinute)
                }
            }

            Section {
                Toggle("Daily Nutrition Summary", isOn: enableBinding(\.dailySummaryEnabled))
                if settings.dailySummaryEnabled {
                    DatePicker("Time", selection: timeBinding($settings.dailySummaryMinutes), displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text("A factual summary of what you logged, without judgements or advice. NutiFit never sends notifications about creators or new posts.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { authorization = await services.notifications.authorizationStatus() }
        .onChange(of: settings) { _, newValue in
            profile.notificationSettings = newValue
            errors.attempt("Save notifications") { try context.save() }
            services.refreshNotifications(profile: profile, context: context)
        }
    }

    /// Turning a type on asks for permission first; if refused it stays off.
    private func enableBinding(_ keyPath: WritableKeyPath<NotificationSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { isOn in
                guard isOn else {
                    settings[keyPath: keyPath] = false
                    return
                }
                Task {
                    let allowed = await services.notifications.requestAuthorizationIfNeeded()
                    authorization = await services.notifications.authorizationStatus()
                    if allowed {
                        settings[keyPath: keyPath] = true
                    } else {
                        errors.report(AppError.notificationsDenied)
                    }
                }
            }
        )
    }

    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            }
        )
    }
}

// MARK: - Shared library

/// Connects the shared iCloud Drive folder and shows the sync status.
struct SharedLibraryView: View {
    @Environment(\.modelContext) private var context
    @Environment(SharedLibraryService.self) private var library
    @Environment(PrivateBackupService.self) private var backup
    @Environment(ErrorCenter.self) private var errors
    @State private var showingFolderPicker = false
    @State private var confirmDisconnect = false
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(library.phase.label)
                        if case .failed(let message) = library.phase {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                        if let date = library.lastSyncDate {
                            Text("Last synced \(date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                        }
                        if let report = library.lastReport, report.pendingDownloads > 0 {
                            Text("Waiting for iCloud Drive to download \(report.pendingDownloads) file(s).").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: library.phase.systemImage)
                }
                if let folder = library.folderName {
                    LabeledContent("Folder", value: folder)
                    if let report = library.lastReport {
                        LabeledContent("iPhones using it", value: "\(report.devicesSeen)")
                    }
                    Button {
                        Task {
                            isWorking = true
                            await library.syncNow()
                            isWorking = false
                        }
                    } label: {
                        HStack {
                            Text("Sync Now")
                            if isWorking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isWorking)
                }
            } header: {
                Text("Status")
            }

            Section {
                Button(library.isConnected ? "Choose Another Folder…" : "Choose Shared Folder…") { showingFolderPicker = true }
                if library.isConnected {
                    Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                }
            } footer: {
                Text("Both iPhones must choose the same folder. Recipes are copied there automatically; diaries, goals, water and favorites are never written to it.")
            }

            Section("How to set it up (free)") {
                VStack(alignment: .leading, spacing: 8) {
                    step(1, "On the first iPhone, open the Files app → iCloud Drive and create a folder, e.g. “NutiFit Recipes”.")
                    step(2, "Touch and hold the folder → Share → choose “Collaborate”, set “Only invited people” and “Can make changes”, and send the invitation to the other person.")
                    step(3, "The other person opens the invitation; the folder appears in their iCloud Drive.")
                    step(4, "On each iPhone, tap “Choose Shared Folder…” above and select that folder.")
                }
                .font(.callout)
            }
        }
        .navigationTitle("Shared Library")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await library.syncNow() }
        .fileImporter(isPresented: $showingFolderPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                Task {
                    isWorking = true
                    defer { isWorking = false }
                    do {
                        try await library.connect(to: url, backupFolder: backup.folderURL)
                    } catch {
                        errors.report(error, context: "Connect shared folder")
                    }
                }
            case .failure(let error):
                errors.report(error, context: "Folder picker")
            }
        }
        .confirmationDialog("Disconnect the shared library?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { library.disconnect() }
        } message: {
            Text("Recipes stay on this iPhone and in the folder, but changes will no longer reach the other iPhone.")
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").fontWeight(.semibold).monospacedDigit()
            Text(text)
        }
    }
}

// MARK: - Backup

struct BackupSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(PrivateBackupService.self) private var backup
    @Environment(SharedLibraryService.self) private var library
    @Environment(ErrorCenter.self) private var errors
    private enum PickerMode { case folder, restoreFile }
    @State private var picker: PickerMode?
    @State private var restoreMessage: String?

    var body: some View {
        Form {
            Section {
                if let folder = backup.folderName {
                    LabeledContent("Folder", value: folder)
                    if let date = backup.lastBackupDate {
                        LabeledContent("Last backup", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let error = backup.lastError {
                        Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    }
                    Button("Back Up Now") {
                        errors.attempt("Back up") { try backup.backUpNow(context: context) }
                    }
                    Button("Choose Another Folder…") { picker = .folder }
                } else {
                    Label("Automatic backup is off. If this iPhone is lost or NutiFit is deleted, your diary can’t be recovered.", systemImage: "exclamationmark.shield")
                        .foregroundStyle(.orange)
                    Button("Choose Backup Folder…") { picker = .folder }
                }
            } header: {
                Text("Automatic Backup")
            } footer: {
                Text("Profiles, diary, water, goals, preferences, favorites and custom meals are saved as one file in a folder you choose — for example “iCloud Drive/NutiFit Backup”. Don’t share that folder: it is private. NutiFit updates the file automatically when you leave the app.")
            }

            Section {
                Button("Restore from Backup…") { picker = .restoreFile }
                if let restoreMessage {
                    Text(restoreMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Restore")
            } footer: {
                Text("Use it after reinstalling NutiFit or on a new iPhone. Restoring only adds what is missing; nothing on this iPhone is overwritten or deleted. Recipes come back from the shared library.")
            }
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        // A single importer: SwiftUI only honours one `.fileImporter` per view.
        .fileImporter(
            isPresented: Binding(get: { picker != nil }, set: { if !$0 { picker = nil } }),
            allowedContentTypes: picker == .restoreFile ? [UTType.json] : [UTType.folder]
        ) { result in
            let mode = picker
            picker = nil
            switch result {
            case .success(let url):
                if mode == .restoreFile {
                    errors.attempt("Restore backup") {
                        let summary = try backup.restore(from: url, context: context)
                        restoreMessage = summary.total == 0
                            ? "Nothing to restore: everything in the backup is already on this iPhone."
                            : "Restored \(summary.profiles) profile(s), \(summary.diaryEntries) diary entries, \(summary.waterEntries) water entries and \(summary.otherItems) other items."
                    }
                } else {
                    errors.attempt("Backup folder") {
                        try backup.setFolder(url, libraryFolder: library.folderURL, context: context)
                    }
                }
            case .failure(let error):
                errors.report(error, context: "File picker")
            }
        }
    }
}

// MARK: - Privacy & About

struct PrivacyView: View {
    var body: some View {
        List {
            Section("What stays private") {
                Text("Your diary, history, water log, goals and targets, food preferences, favorites, custom meals and notification settings. They are stored per profile on this iPhone and copied only to the backup folder you choose.")
            }
            Section("What is shared") {
                Text("Only recipes, as files in the shared folder you choose. The folder is shared through iCloud Drive with the people you invite in the Files app.")
            }
            Section("Internet access") {
                Text("NutiFit connects to the internet only to search Open Food Facts when you ask it to and to read a recipe link you paste. Folder syncing is done by iCloud Drive. There are no accounts, ads or analytics.")
            }
            Section("Nutrition data") {
                Text("Values come from the bundled catalog (USDA FoodData Central), Open Food Facts, or what you enter. NutiFit doesn’t give medical or dietary advice and doesn’t calculate targets.")
            }
            Section("Deleting data") {
                Text("Deleting a profile removes its personal data from this iPhone; the next backup no longer contains it. Deleting a recipe removes it from both iPhones.")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AboutView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: services.configuration.appVersion)
                LabeledContent("Build", value: services.configuration.buildNumber)
                LabeledContent("Food catalog", value: "\(FoodCatalog.bundled.foods.count) foods, v\(FoodCatalog.bundled.version)")
            }
            if let warning = services.storageWarning {
                Section { Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("Data sources") {
                Text("Food catalog values: USDA FoodData Central, SR Legacy (public domain).")
                Text("Packaged products: Open Food Facts (openfoodfacts.org), available under the Open Database License.")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
