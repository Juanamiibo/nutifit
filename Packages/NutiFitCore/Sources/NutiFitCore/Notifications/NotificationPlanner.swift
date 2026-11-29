import Foundation

/// Per-profile notification preferences. Stored inside the profile (private data).
public struct NotificationSettings: Codable, Hashable, Sendable {

    public struct MealReminder: Codable, Hashable, Sendable, Identifiable {
        public var meal: MealType
        public var isEnabled: Bool
        /// Minutes after midnight.
        public var minutes: Int
        public var id: MealType { meal }

        public init(meal: MealType, isEnabled: Bool = true, minutes: Int? = nil) {
            self.meal = meal
            self.isEnabled = isEnabled
            self.minutes = minutes ?? meal.defaultReminderMinutes
        }
    }

    public var mealRemindersEnabled: Bool
    public var mealReminders: [MealReminder]
    public var waterRemindersEnabled: Bool
    public var waterIntervalMinutes: Int
    public var waterStartMinutes: Int
    public var waterEndMinutes: Int
    public var dailySummaryEnabled: Bool
    public var dailySummaryMinutes: Int

    public init(
        mealRemindersEnabled: Bool = false,
        mealReminders: [MealReminder] = MealType.allCases.map { MealReminder(meal: $0) },
        waterRemindersEnabled: Bool = false,
        waterIntervalMinutes: Int = 120,
        waterStartMinutes: Int = 9 * 60,
        waterEndMinutes: Int = 21 * 60,
        dailySummaryEnabled: Bool = false,
        dailySummaryMinutes: Int = 21 * 60 + 30
    ) {
        self.mealRemindersEnabled = mealRemindersEnabled
        self.mealReminders = mealReminders
        self.waterRemindersEnabled = waterRemindersEnabled
        self.waterIntervalMinutes = waterIntervalMinutes
        self.waterStartMinutes = waterStartMinutes
        self.waterEndMinutes = waterEndMinutes
        self.dailySummaryEnabled = dailySummaryEnabled
        self.dailySummaryMinutes = dailySummaryMinutes
    }

    public var anyEnabled: Bool {
        (mealRemindersEnabled && mealReminders.contains(where: \.isEnabled)) || waterRemindersEnabled || dailySummaryEnabled
    }
}

/// A local notification to schedule, independent of UserNotifications.
public struct PlannedNotification: Hashable, Sendable {
    public enum Trigger: Hashable, Sendable {
        /// Repeats every day at the given time.
        case daily(hour: Int, minute: Int)
        /// Fires once on a specific date.
        case once(DateComponents)
    }

    public var identifier: String
    public var title: String
    public var body: String
    public var trigger: Trigger
}

/// Builds the notifications for ONE profile. Identifiers carry the profile id,
/// so switching profile removes exactly that profile's requests and nothing else.
public enum NotificationPlanner {

    /// iOS keeps at most 64 pending local notifications per app.
    public static let systemLimit = 64

    public static func identifierPrefix(for profileID: UUID) -> String {
        "nutifit.\(profileID.uuidString)."
    }

    /// - Parameters:
    ///   - todaySummary: what has been logged today, used for today's summary text.
    ///   - targets: the profile's own reference targets (shown for context only).
    public static func plan(
        profileID: UUID,
        settings: NotificationSettings,
        todaySummary: Macros?,
        targets: Macros?,
        now: Date,
        calendar: Calendar,
        summaryDays: Int = 7
    ) -> [PlannedNotification] {
        let prefix = identifierPrefix(for: profileID)
        var result: [PlannedNotification] = []

        if settings.mealRemindersEnabled {
            for reminder in settings.mealReminders where reminder.isEnabled {
                result.append(PlannedNotification(
                    identifier: prefix + "meal.\(reminder.meal.rawValue)",
                    title: reminder.meal.label,
                    body: "Remember to log your \(reminder.meal.label.lowercased()) in NutiFit.",
                    trigger: .daily(hour: reminder.minutes / 60 % 24, minute: reminder.minutes % 60)
                ))
            }
        }

        if settings.waterRemindersEnabled, settings.waterIntervalMinutes >= 30 {
            var minute = settings.waterStartMinutes
            while minute <= settings.waterEndMinutes && minute < 24 * 60 {
                result.append(PlannedNotification(
                    identifier: prefix + "water.\(minute)",
                    title: "Water",
                    body: "Time for a glass of water? Log it in NutiFit.",
                    trigger: .daily(hour: minute / 60, minute: minute % 60)
                ))
                minute += settings.waterIntervalMinutes
            }
        }

        if settings.dailySummaryEnabled {
            let hour = settings.dailySummaryMinutes / 60 % 24
            let minute = settings.dailySummaryMinutes % 60
            let today = calendar.startOfDay(for: now)
            for offset in 0..<max(1, summaryDays) {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                      let fireDate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                      fireDate > now else { continue }
                let body: String
                if offset == 0, let todaySummary {
                    body = summaryText(todaySummary, targets: targets)
                } else {
                    body = "Open NutiFit to review today’s nutrition."
                }
                var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                components.second = 0
                result.append(PlannedNotification(
                    identifier: prefix + "summary.\(DayKey.key(for: day, calendar: calendar))",
                    title: "Daily Nutrition Summary",
                    body: body,
                    trigger: .once(components)
                ))
            }
        }
        return Array(result.prefix(systemLimit))
    }

    /// Neutral, factual summary. No judgement or advice, targets shown only as reference.
    public static func summaryText(_ consumed: Macros, targets: Macros?) -> String {
        let r = consumed.rounded()
        var energy = "\(Int(r.energyKcal)) kcal"
        if let target = targets?.energyKcal, target > 0 { energy += " of \(Int(NutritionRounding.kcal(target))) kcal" }
        return "Logged so far today: \(energy) · Protein \(NumberFormatting.quantity(r.protein)) g · Carbs \(NumberFormatting.quantity(r.carbohydrates)) g · Fat \(NumberFormatting.quantity(r.fat)) g."
    }
}
