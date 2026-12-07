#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Personal data of one profile must never be visible to, or changeable by, the other.
@MainActor
@Suite("Profile separation", .serialized)
struct ProfileSeparationTests {
    private let day = DayKey(rawValue: 20261201)!
    private let meal = Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)

    @MainActor
    private struct Fixture {
        let stack: TestStack
        let juan: Profile
        let dad: Profile
        var juanDiary: DiaryStore { DiaryStore(context: stack.context, profileID: juan.id) }
        var dadDiary: DiaryStore { DiaryStore(context: stack.context, profileID: dad.id) }
        var juanWater: WaterStore { WaterStore(context: stack.context, profileID: juan.id) }
        var dadWater: WaterStore { WaterStore(context: stack.context, profileID: dad.id) }
    }

    private func makeFixture() throws -> Fixture {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        return Fixture(stack: stack, juan: try profiles.create(name: "Juan"), dad: try profiles.create(name: "Dad"))
    }

    @Test func diariesOnlyShowTheirOwnEntries() throws {
        let f = try makeFixture()
        try f.juanDiary.add(name: "Juan lunch", mealType: .lunch, nutrients: meal, on: day)
        try f.dadDiary.add(name: "Dad lunch", mealType: .lunch, nutrients: meal, on: day)
        try f.dadDiary.add(name: "Dad dinner", mealType: .dinner, nutrients: meal, on: day)

        #expect(try f.juanDiary.entries(on: day).map(\.name) == ["Juan lunch"])
        #expect(try f.dadDiary.entries(on: day).map(\.name) == ["Dad lunch", "Dad dinner"])
        #expect(try f.juanDiary.entries(from: day.adding(days: -30), through: day).count == 1)
        #expect(try f.juanDiary.count() == 1)
        #expect(try f.dadDiary.count() == 2)
    }

    @Test func aProfileCannotReadUpdateOrDeleteAnotherProfilesEntry() throws {
        let f = try makeFixture()
        let dadEntry = try f.dadDiary.add(name: "Dad lunch", mealType: .lunch, nutrients: meal, on: day)

        #expect(try f.juanDiary.entry(id: dadEntry.id) == nil)
        #expect(throws: NutriFitError.notFound(item: "diary entry")) {
            try f.juanDiary.update(dadEntry, name: "Hacked", mealType: .lunch, nutrients: .zero)
        }
        #expect(throws: NutriFitError.notFound(item: "diary entry")) {
            try f.juanDiary.delete(dadEntry)
        }
        let untouched = try #require(try f.dadDiary.entry(id: dadEntry.id))
        #expect(untouched.name == "Dad lunch")
        #expect(untouched.nutrients == meal)
    }

    @Test func waterIsSeparatedPerProfile() throws {
        let f = try makeFixture()
        let dadGlass = try f.dadWater.add(milliliters: 500, on: day)
        try f.juanWater.add(milliliters: 250, on: day)

        #expect(try f.juanWater.total(on: day) == 250)
        #expect(try f.dadWater.total(on: day) == 500)
        #expect(throws: NutriFitError.self) { try f.juanWater.delete(dadGlass) }
        #expect(throws: NutriFitError.self) { try f.juanWater.update(dadGlass, milliliters: 1) }
        #expect(try f.dadWater.total(on: day) == 500)
    }

    @Test func deletingAProfileRemovesOnlyItsOwnData() throws {
        let f = try makeFixture()
        try f.juanDiary.add(name: "Juan lunch", mealType: .lunch, nutrients: meal, on: day)
        try f.juanWater.add(milliliters: 250, on: day)
        try f.dadDiary.add(name: "Dad lunch", mealType: .lunch, nutrients: meal, on: day)
        try f.dadWater.add(milliliters: 500, on: day)
        try RecipeStore(context: f.stack.context).create(RecipeDraft(title: "Shared stew"))

        let juanID = f.juan.id
        try ProfileStore(context: f.stack.context, maximumProfiles: 2).delete(f.juan)

        // Nothing of Juan remains, not even orphaned records.
        let orphanDiary = try f.stack.context.fetch(FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == juanID }))
        let orphanWater = try f.stack.context.fetch(FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == juanID }))
        #expect(orphanDiary.isEmpty)
        #expect(orphanWater.isEmpty)

        // Dad's data and the shared library are untouched.
        #expect(try f.dadDiary.count() == 1)
        #expect(try f.dadWater.total(on: day) == 500)
        #expect(try RecipeStore(context: f.stack.context).count() == 1)
    }

    @Test func libraryIsSharedByBothProfiles() throws {
        // The library has no owner: both profiles see the same recipes.
        let f = try makeFixture()
        let recipes = RecipeStore(context: f.stack.context)
        try recipes.create(RecipeDraft(title: "Shared stew"))
        #expect(try recipes.allRecipes().count == 1)
    }
}
#endif
