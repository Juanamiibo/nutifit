import Foundation

/// Length of a history view.
public enum HistoryPeriod: String, CaseIterable, Sendable, Identifiable {
    case week
    case month

    public var id: String { rawValue }
    public var dayCount: Int { self == .week ? 7 : 30 }
    public var displayName: String { self == .week ? "Week" : "Month" }

    /// The `dayCount` days ending on `last`, oldest first.
    public func days(endingOn last: DayKey) -> [DayKey] {
        (0..<dayCount).reversed().map { last.adding(days: -$0) }
    }
}

/// What a chart shows for each day.
public enum NutrientMetric: String, CaseIterable, Sendable, Identifiable {
    case calories
    case protein
    case carbohydrates
    case fat

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .calories: "Calories"
        case .protein: "Protein"
        case .carbohydrates: "Carbs"
        case .fat: "Fat"
        }
    }

    public var unit: String { self == .calories ? "kcal" : "g" }

    public func value(of nutrients: Nutrients) -> Double {
        switch self {
        case .calories: nutrients.energyKcal
        case .protein: nutrients.protein
        case .carbohydrates: nutrients.carbohydrates
        case .fat: nutrients.fat
        }
    }

    public func target(in targets: NutritionTargets) -> Double? {
        switch self {
        case .calories: targets.energyKcal
        case .protein: targets.protein
        case .carbohydrates: targets.carbohydrates
        case .fat: targets.fat
        }
    }

    public func format(_ value: Double) -> String {
        self == .calories ? NutritionFormat.kcal(value) : NutritionFormat.grams(value)
    }
}

/// One day of a period: its summary, or nil when nothing was logged.
public struct HistoryDay: Hashable, Sendable, Identifiable {
    public var day: DayKey
    public var summary: DaySummary?
    public var id: Int { day.rawValue }
}

/// Totals and averages of a period, honest about missing data:
/// days without entries are gaps (not zeros) and are left out of averages.
public struct PeriodSummary: Hashable, Sendable {
    public var days: [HistoryDay]

    public init(days: [DayKey], lines: [DayKey: [DiaryLine]]) {
        self.days = days.map { day in
            let dayLines = lines[day] ?? []
            return HistoryDay(day: day, summary: dayLines.isEmpty ? nil : DaySummary(lines: dayLines))
        }
    }

    public var loggedDays: [HistoryDay] { days.filter { $0.summary != nil } }

    /// Average per logged day; nil when no day has entries.
    public var average: Nutrients? {
        let logged = loggedDays.compactMap(\.summary?.total)
        guard !logged.isEmpty else { return nil }
        return logged.total().scaled(by: 1 / Double(logged.count))
    }

    /// Logged days whose entries include partial recipe data (real values higher).
    public var partialDays: Int { loggedDays.filter { $0.summary?.hasPartialData == true }.count }

    /// Logged days within ±`tolerance` of the metric's target; nil without a target.
    public func daysWithinTarget(_ metric: NutrientMetric, targets: NutritionTargets, tolerance: Double = 0.1) -> Int? {
        guard let target = metric.target(in: targets), target > 0 else { return nil }
        return loggedDays.filter { day in
            guard let total = day.summary?.total else { return false }
            return abs(metric.value(of: total) - target) <= target * tolerance
        }.count
    }

    /// Highest daily value of the metric, for the chart scale.
    public func maximum(_ metric: NutrientMetric) -> Double {
        loggedDays.compactMap { $0.summary.map { metric.value(of: $0.total) } }.max() ?? 0
    }
}
