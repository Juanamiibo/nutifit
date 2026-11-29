import Foundation

/// Minimal description of something logged on a given day, independent of persistence.
public struct LoggedNutrition: Hashable, Sendable {
    public var date: Date
    public var macros: Macros
    public var status: NutritionStatus

    public init(date: Date, macros: Macros, status: NutritionStatus) {
        self.date = date
        self.macros = macros
        self.status = status
    }
}

public struct DaySummary: Hashable, Sendable, Identifiable {
    /// Start of the day in the calendar used for aggregation.
    public var day: Date
    public var macros: Macros
    public var entryCount: Int
    public var status: NutritionStatus
    public var waterMl: Double

    public var id: Date { day }
    public var hasEntries: Bool { entryCount > 0 }
}

/// Consumed vs. target for one nutrient. Purely descriptive: no judgement, no advice.
public struct TargetProgress: Hashable, Sendable {
    public var consumed: Double
    public var target: Double?

    public init(consumed: Double, target: Double?) {
        self.consumed = consumed
        self.target = (target ?? 0) > 0 ? target : nil
    }

    /// consumed / target, unclamped. `nil` when no target is set.
    public var fraction: Double? {
        guard let target else { return nil }
        return consumed / target
    }

    /// Positive when below target, negative when above. `nil` without a target.
    public var difference: Double? {
        guard let target else { return nil }
        return target - consumed
    }
}

/// Daily / weekly / monthly aggregation used by Home and the Diary history.
public enum NutritionAggregator {

    /// Groups items per calendar day and returns one summary per day in `interval`
    /// (days without entries are included with zero values).
    public static func dailySeries(
        items: [LoggedNutrition],
        water: [(date: Date, milliliters: Double)] = [],
        in interval: DateInterval,
        calendar: Calendar
    ) -> [DaySummary] {
        var grouped: [Date: (Macros, Int, [NutritionStatus])] = [:]
        func inRange(_ date: Date) -> Bool { date >= interval.start && date < interval.end }
        for item in items where inRange(item.date) {
            let day = calendar.startOfDay(for: item.date)
            var bucket = grouped[day] ?? (.zero, 0, [])
            bucket.0 += item.macros
            bucket.1 += 1
            bucket.2.append(item.status)
            grouped[day] = bucket
        }
        var waterByDay: [Date: Double] = [:]
        for entry in water where inRange(entry.date) {
            waterByDay[calendar.startOfDay(for: entry.date), default: 0] += entry.milliliters
        }
        return days(in: interval, calendar: calendar).map { day in
            let bucket = grouped[day]
            return DaySummary(
                day: day,
                macros: bucket?.0 ?? .zero,
                entryCount: bucket?.1 ?? 0,
                status: NutritionStatus.combined(bucket?.2 ?? []),
                waterMl: waterByDay[day] ?? 0
            )
        }
    }

    /// Start-of-day dates covering `interval` (end exclusive).
    public static func days(in interval: DateInterval, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var day = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    public static func dayInterval(containing date: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    public static func weekInterval(containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: .weekOfYear, for: date) ?? dayInterval(containing: date, calendar: calendar)
    }

    public static func monthInterval(containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? dayInterval(containing: date, calendar: calendar)
    }

    /// Average per day. By default only days with at least one entry are counted,
    /// so unlogged days don't drag the average down.
    public static func average(of summaries: [DaySummary], loggedDaysOnly: Bool = true) -> Macros {
        let relevant = loggedDaysOnly ? summaries.filter(\.hasEntries) : summaries
        guard !relevant.isEmpty else { return .zero }
        return Macros.sum(relevant.map(\.macros)).scaled(by: 1 / Double(relevant.count))
    }

    public static func averageWater(of summaries: [DaySummary]) -> Double {
        let relevant = summaries.filter { $0.waterMl > 0 }
        guard !relevant.isEmpty else { return 0 }
        return relevant.map(\.waterMl).reduce(0, +) / Double(relevant.count)
    }
}

/// Stable "yyyy-MM-dd" keys for calendar days, computed in a given calendar/time zone.
public enum DayKey {
    public static func key(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}
