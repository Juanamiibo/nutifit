#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 6: week and month history built from stored entries.
@MainActor
@Suite("History data", .serialized)
struct HistoryDataTests {
    private let last = DayKey(rawValue: 20261202)!

    @Test func weekReflectsStoredEntriesPerProfile() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        let juan = try profiles.create(name: "Juan")
        let dad = try profiles.create(name: "Dad")
        let diary = DiaryStore(context: stack.context, profileID: juan.id)
        let meal = Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)
        try diary.add(name: "Lunch", mealType: .lunch, nutrients: meal, on: last)
        try diary.add(name: "Dinner", mealType: .dinner, nutrients: meal, on: last)
        try diary.add(name: "Lunch", mealType: .lunch, nutrients: meal, on: last.adding(days: -3))
        try diary.add(name: "Too old", mealType: .lunch, nutrients: meal, on: last.adding(days: -7))
        try DiaryStore(context: stack.context, profileID: dad.id).add(name: "Dad", mealType: .lunch, nutrients: meal, on: last)

        let week = try diary.period(.week, endingOn: last)
        #expect(week.days.count == 7)
        #expect(week.loggedDays.map(\.day) == [last.adding(days: -3), last])
        #expect(week.days.last?.summary?.total.energyKcal == 1200)
        #expect(week.average?.energyKcal == 900, "Average of the two logged days only")

        let month = try diary.period(.month, endingOn: last)
        #expect(month.loggedDays.count == 3)

        let dadWeek = try DiaryStore(context: stack.context, profileID: dad.id).period(.week, endingOn: last)
        #expect(dadWeek.loggedDays.count == 1)
        #expect(dadWeek.average?.energyKcal == 600)
    }
}
#endif
