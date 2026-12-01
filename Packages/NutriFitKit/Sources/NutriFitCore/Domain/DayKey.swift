import Foundation

/// A calendar day (year, month, day) independent of time zone and of the user's
/// calendar setting, stored as the integer `yyyymmdd` (for example 20261201).
///
/// Diary and water records belong to a *day*, not to an instant: a breakfast logged
/// on 1 December stays on 1 December even if the phone later changes time zone.
/// The integer form sorts chronologically, so weeks and months are simple range
/// queries in the database.
public struct DayKey: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: Int

    /// Creates a key from its `yyyymmdd` form. Returns nil if it is not a real date
    /// (for example 20230229).
    public init?(rawValue: Int) {
        let year = rawValue / 10_000
        let month = (rawValue / 100) % 100
        let day = rawValue % 100
        self.init(year: year, month: month, day: day)
    }

    /// Creates a key from its components. Returns nil if it is not a real date.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return nil
        }
        let calendar = DayKey.gregorian(in: TimeZone(identifier: "UTC")!)
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        // Foundation rolls invalid days over (Feb 30 -> Mar 2); reject those.
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else {
            return nil
        }
        self.rawValue = year * 10_000 + month * 100 + day
    }

    /// The day on which `date` falls in `timeZone` (the device's by default).
    public init(date: Date, timeZone: TimeZone = .current) {
        let components = DayKey.gregorian(in: timeZone).dateComponents([.year, .month, .day], from: date)
        // A Gregorian calendar always yields valid components.
        self.init(year: components.year!, month: components.month!, day: components.day!)!
    }

    /// Today in the device's time zone.
    public static func today(timeZone: TimeZone = .current) -> DayKey {
        DayKey(date: Date(), timeZone: timeZone)
    }

    public var year: Int { rawValue / 10_000 }
    public var month: Int { (rawValue / 100) % 100 }
    public var day: Int { rawValue % 100 }

    /// Midnight at the start of this day in `timeZone`.
    public func startDate(timeZone: TimeZone = .current) -> Date {
        DayKey.gregorian(in: timeZone).date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// The day `days` days later (negative values go back in time).
    public func adding(days: Int) -> DayKey {
        let calendar = DayKey.gregorian(in: TimeZone(identifier: "UTC")!)
        let date = calendar.date(byAdding: .day, value: days, to: startDate(timeZone: calendar.timeZone))!
        return DayKey(date: date, timeZone: calendar.timeZone)
    }

    /// ISO 8601 form, for example "2026-12-01".
    public var description: String {
        let y = String(year).leftPadded(to: 4)
        let m = String(month).leftPadded(to: 2)
        let d = String(day).leftPadded(to: 2)
        return "\(y)-\(m)-\(d)"
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    private static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
