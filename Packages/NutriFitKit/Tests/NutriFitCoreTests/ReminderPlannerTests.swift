import Foundation
import Testing
@testable import NutriFitCore

@Suite("Reminders")
struct ReminderPlannerTests {
    @Test func nothingIsPlannedByDefault() {
        #expect(ReminderPlanner.plan(.default).isEmpty)
        #expect(!NotificationSettings.default.anyEnabled)
    }

    @Test func mealRemindersUseTheProfileMealTimes() {
        var settings = NotificationSettings(mealReminders: true)
        settings.schedule.set(MealTime(hour: 13, minute: 30), for: .lunch)
        let plan = ReminderPlanner.plan(settings)
        #expect(plan.map(\.id) == ["meal-breakfast", "meal-lunch", "meal-snack", "meal-dinner"])
        #expect(plan[1].time == MealTime(hour: 13, minute: 30))
        #expect(plan[1].title == "Lunch time")
    }

    @Test func waterRemindersEveryIntervalWithinTheWindow() {
        let settings = NotificationSettings(waterReminders: true, waterIntervalHours: 3, waterStart: MealTime(hour: 9, minute: 0), waterEnd: MealTime(hour: 21, minute: 0))
        let plan = ReminderPlanner.plan(settings)
        #expect(plan.map(\.time.text) == ["09:00", "12:00", "15:00", "18:00", "21:00"])
        #expect(Set(plan.map(\.id)).count == plan.count, "Unique identifiers")
    }

    @Test func waterIntervalIsClampedAndCapped() {
        let hourly = NotificationSettings(waterReminders: true, waterIntervalHours: 0, waterStart: MealTime(hour: 0, minute: 0), waterEnd: MealTime(hour: 23, minute: 59))
        #expect(ReminderPlanner.plan(hourly).count == ReminderPlanner.maximumWaterReminders)
    }

    @Test func dailySummaryAtItsTime() {
        let plan = ReminderPlanner.plan(NotificationSettings(dailySummary: true, summaryTime: MealTime(hour: 21, minute: 45)))
        #expect(plan.map(\.id) == ["daily-summary"])
        #expect(plan[0].time.text == "21:45")
    }

    @Test func settingsRoundTripAndFallBackToDefaults() {
        let settings = NotificationSettings(mealReminders: true, waterReminders: true, waterIntervalHours: 1, dailySummary: true)
        #expect(NotificationSettings.decoded(from: settings.encoded()) == settings)
        #expect(NotificationSettings.decoded(from: nil) == .default)
        #expect(NotificationSettings.decoded(from: Data("garbage".utf8)) == .default)
    }
}
