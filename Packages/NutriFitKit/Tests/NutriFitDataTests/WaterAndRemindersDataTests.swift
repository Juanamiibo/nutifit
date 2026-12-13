#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 8: water tracking settings, corrections, and reminder settings per profile.
@MainActor
@Suite("Water and reminders data", .serialized)
struct WaterAndRemindersDataTests {
    private let day = DayKey(rawValue: 20261207)!

    @Test func waterSettingsAreSavedAndValidated() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context)
        let juan = try profiles.create(name: "Juan")
        #expect(!juan.waterTrackingEnabled, "Water tracking is optional and off by default")
        try profiles.updateWater(juan, enabled: true, goalMl: 2500)
        #expect(juan.waterTrackingEnabled)
        #expect(juan.waterGoalMl == 2500)
        #expect(throws: NutriFitError.self) { try profiles.updateWater(juan, enabled: true, goalMl: 50) }
        #expect(juan.waterGoalMl == 2500)
    }

    @Test func tooMuchWaterCanBeCorrected() throws {
        let stack = try TestStack()
        let juan = try ProfileStore(context: stack.context).create(name: "Juan")
        let water = WaterStore(context: stack.context, profileID: juan.id)
        try water.add(milliliters: 250, on: day)
        let mistake = try water.add(milliliters: 500, on: day)
        #expect(try water.total(on: day) == 750)
        try water.delete(mistake)
        #expect(try water.total(on: day) == 250)
        let glass = try #require(try water.entries(on: day).first)
        try water.update(glass, milliliters: 330)
        #expect(try water.total(on: day) == 330)
    }

    /// The − 100 ml and − 50 ml buttons.
    @Test func waterCanBeTakenOffInSteps() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        let juan = try profiles.create(name: "Juan")
        let jorge = try profiles.create(name: "Jorge")
        let water = WaterStore(context: stack.context, profileID: juan.id)
        let other = WaterStore(context: stack.context, profileID: jorge.id)
        try other.add(milliliters: 500, on: day)
        try water.add(milliliters: 250, on: day, at: Date(timeIntervalSince1970: 1_000))
        try water.add(milliliters: 100, on: day, at: Date(timeIntervalSince1970: 2_000))

        #expect(try water.remove(milliliters: 100, on: day) == 100)
        #expect(try water.entries(on: day).map(\.milliliters) == [250], "The latest record goes first")
        #expect(try water.remove(milliliters: 50, on: day) == 50)
        #expect(try water.entries(on: day).map(\.milliliters) == [200], "A record can be reduced")
        #expect(try water.remove(milliliters: 500, on: day) == 200, "Never below zero")
        #expect(try water.total(on: day) == 0)
        #expect(try water.remove(milliliters: 100, on: day) == 0)
        #expect(try other.total(on: day) == 500, "Other profiles are not touched")
        #expect(throws: NutriFitError.self) { try water.remove(milliliters: -100, on: day) }
    }

    @Test func reminderSettingsAndMealTimesArePerProfile() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        let juan = try profiles.create(name: "Juan")
        let jorge = try profiles.create(name: "Jorge")
        var settings = NotificationSettings(mealReminders: true, dailySummary: true)
        settings.schedule.set(MealTime(hour: 13, minute: 0), for: .lunch)
        try profiles.updateNotifications(juan, settings: settings)

        #expect(juan.notificationSettings == settings)
        #expect(jorge.notificationSettings == .default)
    }

    @Test func nextMealUsesTheProfileMealTimes() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context)
        let juan = try profiles.create(name: "Juan")
        var settings = NotificationSettings()
        settings.schedule.set(MealTime(hour: 22, minute: 0), for: .snack)
        settings.schedule.set(MealTime(hour: 20, minute: 0), for: .dinner)
        try profiles.updateNotifications(juan, settings: settings)
        let diary = DiaryStore(context: stack.context, profileID: juan.id)
        try diary.add(name: "Breakfast", mealType: .breakfast, nutrients: .zero, on: day)
        try diary.add(name: "Lunch", mealType: .lunch, nutrients: .zero, on: day)

        let evening = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: day.startDate())!
        let proposal = try #require(MealSuggestionService.nextMeal(profile: juan, entries: try diary.entries(on: day), recipes: [], at: evening))
        #expect(proposal.meal == .dinner, "Dinner at 20:00 comes before this profile's late snack")
    }
}
#endif
