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
