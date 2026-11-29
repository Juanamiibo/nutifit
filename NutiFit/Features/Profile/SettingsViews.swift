import SwiftUI
import SwiftData
import UserNotifications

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

// MARK: - Sharing & sync

struct LibrarySharingView: View {
    @Environment(LibrarySyncService.self) private var sync
    @State private var confirmLeave = false
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sync.phase.label)
                        if let detail = sync.phase.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                        if let date = sync.lastSyncDate {
                            Text("Last synced \(date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: sync.phase.systemImage)
                }
                if sync.isAvailable {
                    Button {
                        Task {
                            isWorking = true
                            await sync.syncNow()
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

            if let notice = sync.notice {
                Section {
                    Text(notice)
                    Button("OK") { sync.dismissNotice() }
                }
            }

            if sync.isAvailable {
                Section {
                    switch sync.role {
                    case .unknown:
                        LabeledContent("Library", value: "Checking…")
                    case .notShared:
                        LabeledContent("Library", value: "Yours, not shared")
                        Button {
                            Task { await sync.presentSharingController() }
                        } label: {
                            Label("Share Recipe Library…", systemImage: "person.badge.plus")
                        }
                    case .owner(let participants):
                        LabeledContent("Library", value: participants == 0 ? "Invitation sent" : "Shared with \(participants) \(participants == 1 ? "person" : "people")")
                        Button {
                            Task { await sync.presentSharingController() }
                        } label: {
                            Label("Manage Sharing…", systemImage: "person.2.badge.gearshape")
                        }
                    case .participant(let ownerName):
                        LabeledContent("Library", value: "Shared by \(ownerName ?? "another person")")
                        if sync.ownRecipesToMove > 0 {
                            Button {
                                Task { await sync.moveOwnRecipesToSharedLibrary() }
                            } label: {
                                Label("Add My \(sync.ownRecipesToMove) Recipes to the Shared Library", systemImage: "tray.and.arrow.up")
                            }
                        }
                        Button("Leave Shared Library", role: .destructive) { confirmLeave = true }
                    }
                } header: {
                    Text("Shared Recipe Library")
                } footer: {
                    Text("Sharing uses iCloud between two Apple IDs. Only recipes are shared — diaries, history, goals, preferences, water and favorites always stay private to each person.")
                }
            }
        }
        .navigationTitle("Recipe Sharing & Sync")
        .navigationBarTitleDisplayMode(.inline)
        .task { await sync.refreshRole() }
        .refreshable { await sync.syncNow() }
        .confirmationDialog("Leave the shared library?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { Task { await sync.leaveSharedLibrary() } }
        } message: {
            Text("Its recipes will be removed from this iPhone. The owner keeps them, and can invite you again.")
        }
    }
}

struct BackupSettingsView: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppConfiguration.privateBackupKey) private var backupEnabled = true

    var body: some View {
        Form {
            Section {
                Toggle("Back up to my iCloud", isOn: $backupEnabled)
                    .disabled(!services.configuration.cloudKitEnabled)
                LabeledContent("Current state", value: stateText)
            } footer: {
                Text("Profiles, diaries, water, goals, favorites and custom meals are stored on this iPhone and, when this is on, in your own private iCloud database. They are never placed in the shared library and the other person can’t see them. Changes take effect the next time NutiFit starts.")
            }
            Section("When you change iPhone") {
                Text("Sign in with the same Apple ID and install NutiFit: your private data and your recipe library are downloaded from iCloud automatically. If you joined someone else’s library, it reconnects too.")
                    .font(.callout)
            }
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var stateText: String {
        switch services.storageMode {
        case .iCloudBackup: return "Backing up to iCloud"
        case .localOnly(let reason): return reason
        case .inMemory: return "Temporary (testing)"
        }
    }
}

// MARK: - Privacy & About

struct PrivacyView: View {
    var body: some View {
        List {
            Section("What stays private") {
                Text("Your diary, history, water log, goals and targets, food preferences, favorites, custom meals and notification settings. They are stored per profile and are only backed up to your own iCloud account.")
            }
            Section("What is shared") {
                Text("Only the recipe library, and only with people you invite through iCloud sharing. Recipe data is end-to-end encrypted in iCloud.")
            }
            Section("Internet access") {
                Text("NutiFit connects to the internet only to sync with iCloud, to search Open Food Facts when you ask it to, and to read a recipe link you paste. It has no account system, ads or analytics.")
            }
            Section("Nutrition data") {
                Text("Values come from the bundled catalog (USDA FoodData Central), Open Food Facts, or what you enter. NutiFit doesn’t give medical or dietary advice and doesn’t calculate targets.")
            }
            Section("Deleting data") {
                Text("Deleting a profile removes its personal data from this iPhone and from your iCloud backup. Deleting a recipe from a shared library removes it for everyone.")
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
            Section("Data sources") {
                Text("Food catalog values: USDA FoodData Central, SR Legacy (public domain).")
                Text("Packaged products: Open Food Facts (openfoodfacts.org), available under the Open Database License.")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
