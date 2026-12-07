import Foundation

/// A time of day, such as 14:00.
public struct MealTime: Hashable, Codable, Sendable, Comparable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public var minutesOfDay: Int { hour * 60 + minute }

    /// "14:00"
    public var text: String {
        (hour < 10 ? "0" : "") + "\(hour):" + (minute < 10 ? "0" : "") + "\(minute)"
    }

    public static func < (lhs: MealTime, rhs: MealTime) -> Bool {
        lhs.minutesOfDay < rhs.minutesOfDay
    }
}

/// Usual time of each meal for a profile. Used to propose the next meal on Home
/// and, with notifications, as the reminder times.
public struct MealSchedule: Hashable, Codable, Sendable {
    public var breakfast: MealTime
    public var lunch: MealTime
    public var snack: MealTime
    public var dinner: MealTime

    public init(breakfast: MealTime, lunch: MealTime, snack: MealTime, dinner: MealTime) {
        self.breakfast = breakfast
        self.lunch = lunch
        self.snack = snack
        self.dinner = dinner
    }

    /// Typical Spanish meal times.
    public static let standard = MealSchedule(
        breakfast: MealTime(hour: 8, minute: 30),
        lunch: MealTime(hour: 14, minute: 0),
        snack: MealTime(hour: 17, minute: 30),
        dinner: MealTime(hour: 21, minute: 0)
    )

    public func time(for meal: MealType) -> MealTime {
        switch meal {
        case .breakfast: breakfast
        case .lunch: lunch
        case .snack: snack
        case .dinner: dinner
        }
    }

    public mutating func set(_ time: MealTime, for meal: MealType) {
        switch meal {
        case .breakfast: breakfast = time
        case .lunch: lunch = time
        case .snack: snack = time
        case .dinner: dinner = time
        }
    }

    /// The meal to propose now: the first meal not logged yet whose time has not
    /// passed by more than `graceMinutes`. If every remaining meal is long past,
    /// the last remaining one (a late dinner). Nil when all meals are logged.
    public func upcomingMeal(
        at date: Date,
        logged: Set<MealType>,
        calendar: Calendar = .current,
        graceMinutes: Int = 90
    ) -> MealType? {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let now = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let remaining = MealType.allCases
            .filter { !logged.contains($0) }
            .sorted { time(for: $0) < time(for: $1) }
        return remaining.first { time(for: $0).minutesOfDay + graceMinutes >= now } ?? remaining.last
    }
}
