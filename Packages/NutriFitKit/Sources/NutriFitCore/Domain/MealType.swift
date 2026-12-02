import Foundation

/// The four meals of the diary, in the order they appear during the day.
public enum MealType: String, CaseIterable, Codable, Sendable, Identifiable {
    case breakfast
    case lunch
    case snack
    case dinner

    public var id: String { rawValue }

    /// English name shown in the interface.
    public var displayName: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .snack: "Snack"
        case .dinner: "Dinner"
        }
    }

    /// Position of the meal within the day (0 = first).
    public var dayOrder: Int {
        MealType.allCases.firstIndex(of: self)!
    }
}

extension MealType {
    /// The meal usually eaten at `date` (local time): before 11:00 breakfast,
    /// before 16:00 lunch, before 19:00 snack, otherwise dinner. Only a default;
    /// the user can always pick another meal.
    public static func suggested(at date: Date, calendar: Calendar = .current) -> MealType {
        switch calendar.component(.hour, from: date) {
        case ..<11: .breakfast
        case ..<16: .lunch
        case ..<19: .snack
        default: .dinner
        }
    }
}
