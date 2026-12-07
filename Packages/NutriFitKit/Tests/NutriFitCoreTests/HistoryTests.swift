import Testing
@testable import NutriFitCore

@Suite("History")
struct HistoryTests {
    private let last = DayKey(rawValue: 20261202)!

    private func line(_ kcal: Double, _ protein: Double = 0, status: CalculationStatus = .complete) -> DiaryLine {
        DiaryLine(mealType: .lunch, nutrients: Nutrients(energyKcal: kcal, protein: protein, carbohydrates: 0, fat: 0), status: status)
    }

    @Test func periodsEndOnTheGivenDay() {
        let week = HistoryPeriod.week.days(endingOn: last)
        #expect(week.count == 7)
        #expect(week.first == DayKey(rawValue: 20261126))
        #expect(week.last == last)
        let month = HistoryPeriod.month.days(endingOn: last)
        #expect(month.count == 30)
        #expect(month.first == DayKey(rawValue: 20261103))
    }

    @Test func missingDaysAreGapsAndNotInTheAverage() throws {
        let days = HistoryPeriod.week.days(endingOn: last)
        let summary = PeriodSummary(days: days, lines: [
            days[0]: [line(2000, 100)],
            days[3]: [line(1500, 80), line(500, 20)],
            days[6]: [line(2300, 130)]
        ])
        #expect(summary.days.count == 7)
        #expect(summary.loggedDays.count == 3)
        #expect(summary.days[1].summary == nil, "No entries: a gap, not 0 kcal")
        let average = try #require(summary.average)
        #expect(abs(average.energyKcal - (2000 + 2000 + 2300) / 3) < 1e-9)
        #expect(abs(average.protein - (100 + 100 + 130) / 3.0) < 1e-9)
        #expect(summary.maximum(.calories) == 2300)
    }

    @Test func emptyPeriodHasNoAverage() {
        let summary = PeriodSummary(days: HistoryPeriod.week.days(endingOn: last), lines: [:])
        #expect(summary.average == nil)
        #expect(summary.loggedDays.isEmpty)
        #expect(summary.maximum(.protein) == 0)
    }

    @Test func daysWithinTargetUseTenPercentTolerance() {
        let days = HistoryPeriod.week.days(endingOn: last)
        let summary = PeriodSummary(days: days, lines: [
            days[0]: [line(1800)],   // −10 %: within
            days[1]: [line(2250)],   // +12.5 %: outside
            days[2]: [line(2000)]
        ])
        #expect(summary.daysWithinTarget(.calories, targets: NutritionTargets(energyKcal: 2000)) == 2)
        #expect(summary.daysWithinTarget(.protein, targets: NutritionTargets(energyKcal: 2000)) == nil)
    }

    @Test func partialDaysAreCounted() {
        let days = HistoryPeriod.week.days(endingOn: last)
        let summary = PeriodSummary(days: days, lines: [days[5]: [line(900, status: .partial)], days[6]: [line(1000)]])
        #expect(summary.partialDays == 1)
    }

    @Test func metricsReadTheRightValues() {
        let n = Nutrients(energyKcal: 500, protein: 30, carbohydrates: 60, fat: 15)
        #expect(NutrientMetric.allCases.map { $0.value(of: n) } == [500, 30, 60, 15])
        let targets = NutritionTargets(energyKcal: 2000, protein: 120)
        #expect(NutrientMetric.calories.target(in: targets) == 2000)
        #expect(NutrientMetric.fat.target(in: targets) == nil)
    }
}
