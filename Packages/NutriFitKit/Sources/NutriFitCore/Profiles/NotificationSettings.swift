import Foundation

/// Reminder settings of a profile. The meal times are also the profile's meal
/// schedule, used by Home to propose the next meal.
public struct NotificationSettings: Hashable, Codable, Sendable {
    public var mealReminders: Bool
    public var schedule: MealSchedule
    public var waterReminders: Bool
    /// Hours between water reminders (1–4).
    public var waterIntervalHours: Int
    /// Water reminders are only sent between these times.
    public var waterStart: MealTime
    public var waterEnd: MealTime
    public var dailySummary: Bool
    public var summaryTime: MealTime

    public init(
        mealReminders: Bool = false,
        schedule: MealSchedule = .standard,
        waterReminders: Bool = false,
        waterIntervalHours: Int = 2,
        waterStart: MealTime = MealTime(hour: 9, minute: 0),
        waterEnd: MealTime = MealTime(hour: 21, minute: 0),
        dailySummary: Bool = false,
        summaryTime: MealTime = MealTime(hour: 22, minute: 0)
    ) {
        self.mealReminders = mealReminders
        self.schedule = schedule
        self.waterReminders = waterReminders
        self.waterIntervalHours = waterIntervalHours
        self.waterStart = waterStart
        self.waterEnd = waterEnd
        self.dailySummary = dailySummary
        self.summaryTime = summaryTime
    }

    public static let `default` = NotificationSettings()

    public static let waterIntervalRange = 1...4

    public var anyEnabled: Bool { mealReminders || waterReminders || dailySummary }

    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    public static func decoded(from data: Data?) -> NotificationSettings {
        data.flatMap { try? JSONDecoder().decode(NotificationSettings.self, from: $0) } ?? .default
    }
}

/// One local notification to schedule, repeating every day at `time`.
public struct PlannedReminder: Hashable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var time: MealTime
}

/// Turns settings into the daily reminders to schedule. Pure, so it is tested
/// without iOS; the app hands the result to the system notification center.
public enum ReminderPlanner {
    /// Maximum water reminders per day (iOS allows 64 pending notifications in total).
    public static let maximumWaterReminders = 16

    public static func plan(_ settings: NotificationSettings) -> [PlannedReminder] {
        var reminders: [PlannedReminder] = []
        if settings.mealReminders {
            for meal in MealType.allCases {
                reminders.append(PlannedReminder(
                    id: "meal-\(meal.rawValue)",
                    title: "\(meal.displayName) time",
                    body: "Log your \(meal.displayName.lowercased()) in NutriFit.",
                    time: settings.schedule.time(for: meal)
                ))
            }
        }
        if settings.waterReminders {
            let interval = min(max(settings.waterIntervalHours, NotificationSettings.waterIntervalRange.lowerBound), NotificationSettings.waterIntervalRange.upperBound) * 60
            var minute = settings.waterStart.minutesOfDay
            var count = 0
            while minute <= settings.waterEnd.minutesOfDay && count < maximumWaterReminders {
                reminders.append(PlannedReminder(
                    id: "water-\(minute)",
                    title: "Water",
                    body: "Time for a glass of water.",
                    time: MealTime(hour: minute / 60, minute: minute % 60)
                ))
                minute += interval
                count += 1
            }
        }
        if settings.dailySummary {
            reminders.append(PlannedReminder(
                id: "daily-summary",
                title: "Your day in NutriFit",
                body: "Review today's meals and progress.",
                time: settings.summaryTime
            ))
        }
        return reminders
    }
}
