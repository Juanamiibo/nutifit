import Foundation
import Testing
@testable import NutriFitCore

@Suite("DayKey")
struct DayKeyTests {
    private func key(_ raw: Int) -> DayKey {
        DayKey(rawValue: raw)!
    }

    @Test func componentsRoundTrip() {
        let day = DayKey(year: 2026, month: 12, day: 1)!
        #expect(day.rawValue == 20261201)
        #expect(day.year == 2026)
        #expect(day.month == 12)
        #expect(day.day == 1)
        #expect(day.description == "2026-12-01")
    }

    @Test(arguments: [20230229, 20261301, 20260001, 20260431, 20260100, 0, 99999999])
    func invalidDatesAreRejected(raw: Int) {
        #expect(DayKey(rawValue: raw) == nil)
    }

    @Test func leapDayIsAccepted() {
        #expect(DayKey(rawValue: 20240229) != nil)
    }

    @Test func addingDaysCrossesMonthAndYearBoundaries() {
        #expect(key(20261231).adding(days: 1) == key(20270101))
        #expect(key(20270101).adding(days: -1) == key(20261231))
        #expect(key(20240228).adding(days: 1) == key(20240229))
        #expect(key(20230228).adding(days: 1) == key(20230301))
        #expect(key(20261201).adding(days: 30) == key(20261231))
        #expect(key(20261201).adding(days: 0) == key(20261201))
    }

    @Test func orderingIsChronological() {
        #expect(key(20261130) < key(20261201))
        #expect(key(20251231) < key(20260101))
        #expect([key(20261201), key(20250101), key(20261130)].sorted() == [key(20250101), key(20261130), key(20261201)])
    }

    @Test func dayDependsOnTimeZone() {
        // 2026-12-01 23:30 UTC is still 1 December in London but already 2 December in Madrid.
        let instant = Date(timeIntervalSince1970: 1_796_167_800) // 2026-12-01T23:30:00Z
        #expect(DayKey(date: instant, timeZone: TimeZone(identifier: "Europe/London")!) == key(20261201))
        #expect(DayKey(date: instant, timeZone: TimeZone(identifier: "Europe/Madrid")!) == key(20261202))
    }

    @Test func startDateIsMidnightInTheGivenTimeZone() {
        let madrid = TimeZone(identifier: "Europe/Madrid")!
        let start = key(20261202).startDate(timeZone: madrid)
        // Midnight in Madrid (UTC+1 in December) is 23:00 UTC the previous day.
        #expect(start == Date(timeIntervalSince1970: 1_796_166_000)) // 2026-12-01T23:00:00Z
        #expect(DayKey(date: start, timeZone: madrid) == key(20261202))
    }

    @Test func codableUsesStableRepresentation() throws {
        let original = key(20261201)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DayKey.self, from: data)
        #expect(decoded == original)
    }
}
