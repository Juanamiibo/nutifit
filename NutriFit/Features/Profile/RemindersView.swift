import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Meal times (used for the next meal on Home and for reminders) and the
/// profile's local reminders: meals, water and a daily summary.
struct RemindersView: View {
    let profile: Profile

    @Environment(\.modelContext) private var context
    @State private var settings: NotificationSettings
    @State private var notAllowed = false
    @State private var error: NutriFitError?

    init(profile: Profile) {
        self.profile = profile
        _settings = State(initialValue: profile.notificationSettings)
    }

    var body: some View {
        Form {
            Section {
                ForEach(MealType.allCases) { meal in
                    DatePicker(meal.displayName, selection: mealTime(meal), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Meal Times")
            } footer: {
                Text("Home proposes the next meal from these times, and meal reminders use them.")
            }

            Section {
                Toggle("Meal Reminders", isOn: $settings.mealReminders)
                Toggle("Water Reminders", isOn: $settings.waterReminders)
                if settings.waterReminders {
                    Stepper("Every \(settings.waterIntervalHours) h", value: $settings.waterIntervalHours, in: NotificationSettings.waterIntervalRange)
                    DatePicker("From", selection: time(\.waterStart), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: time(\.waterEnd), displayedComponents: .hourAndMinute)
                }
                Toggle("Daily Summary", isOn: $settings.dailySummary)
                if settings.dailySummary {
                    DatePicker("At", selection: time(\.summaryTime), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Reminders")
            } footer: {
                if notAllowed {
                    Text("Notifications are turned off for NutriFit. Turn them on in Settings › Notifications › NutriFit.")
                        .foregroundStyle(.orange)
                } else {
                    Text("Local notifications on this iPhone, only with your permission. The daily summary reminds you to review your day.")
                }
            }
        }
        .navigationTitle("Reminders & Meal Times")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings) { _, newValue in
            save(newValue)
        }
        .errorAlert($error)
    }

    private func save(_ newValue: NotificationSettings) {
        do {
            try ProfileStore(context: context).updateNotifications(profile, settings: newValue)
        } catch {
            self.error = NutriFitError(error, operation: "save the reminders")
            return
        }
        Task {
            notAllowed = !(await NotificationScheduler.apply(newValue))
        }
    }

    private func mealTime(_ meal: MealType) -> Binding<Date> {
        Binding(
            get: { date(from: settings.schedule.time(for: meal)) },
            set: { settings.schedule.set(mealTime(from: $0), for: meal) }
        )
    }

    private func time(_ keyPath: WritableKeyPath<NotificationSettings, MealTime>) -> Binding<Date> {
        Binding(
            get: { date(from: settings[keyPath: keyPath]) },
            set: { settings[keyPath: keyPath] = mealTime(from: $0) }
        )
    }

    private func date(from time: MealTime) -> Date {
        Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
    }

    private func mealTime(from date: Date) -> MealTime {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return MealTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}
