import Foundation

/// A week of the meal plan, Monday to Sunday.
public struct PlanWeek: Hashable, Sendable, Identifiable {
    /// The Monday.
    public let start: DayKey

    public var id: Int { start.rawValue }

    public init(containing day: DayKey) {
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        // 1 = Sunday ... 7 = Saturday.
        let weekday = calendar.component(.weekday, from: day.startDate(timeZone: utc))
        start = day.adding(days: -((weekday + 5) % 7))
    }

    public var days: [DayKey] { (0..<7).map { start.adding(days: $0) } }
    public var end: DayKey { start.adding(days: 6) }
    public var next: PlanWeek { PlanWeek(containing: start.adding(days: 7)) }
    public var previous: PlanWeek { PlanWeek(containing: start.adding(days: -7)) }

    public func contains(_ day: DayKey) -> Bool { start <= day && day <= end }
}

/// Rules for planned meals.
public enum PlanRules {
    /// Servings to cook. 0 = leftovers of something already cooked: the meal is in
    /// the plan but needs no shopping.
    public static let servingsRange = 0...50

    public static func validatedServings(_ servings: Int) throws -> Int {
        guard servingsRange.contains(servings) else {
            throw NutriFitError.invalidInput(field: "Servings", reason: "Use a number from 0 (leftovers) to 50.")
        }
        return servings
    }

    /// "4 servings", "1 serving", "Leftovers".
    public static func servingsText(_ servings: Int) -> String {
        switch servings {
        case 0: "Leftovers"
        case 1: "1 serving"
        default: "\(servings) servings"
        }
    }
}
