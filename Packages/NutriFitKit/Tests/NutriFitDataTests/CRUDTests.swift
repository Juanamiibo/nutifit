#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 1 completion criterion: save, retrieve, modify and delete data.
@MainActor
@Suite("CRUD", .serialized)
struct CRUDTests {
    private let day = DayKey(rawValue: 20261201)!
    private let toast = Nutrients(energyKcal: 250, protein: 9, carbohydrates: 40, fat: 6)

    // MARK: Profiles

    @Test func profileCreateReadRenameDelete() throws {
        let stack = try TestStack()
        let store = ProfileStore(context: stack.context, maximumProfiles: 2)

        let created = try store.create(name: "  Juan ")
        #expect(created.name == "Juan")
        #expect(try store.allProfiles().map(\.name) == ["Juan"])
        #expect(try store.profile(id: created.id)?.name == "Juan")

        try store.rename(created, to: "Juanma")
        #expect(try store.profile(id: created.id)?.name == "Juanma")

        try store.delete(created)
        #expect(try store.allProfiles().isEmpty)
        #expect(try store.profile(id: created.id) == nil)
    }

    @Test func onlyOneProfilePerIPhone() throws {
        let stack = try TestStack()
        let store = ProfileStore(context: stack.context)
        try store.create(name: "Juan")
        #expect(throws: NutriFitError.self) { try store.create(name: "Jorge") }
        #expect(try store.allProfiles().count == 1)
    }

    @Test func duplicateProfileNamesAreRejected() throws {
        let stack = try TestStack()
        let store = ProfileStore(context: stack.context, maximumProfiles: 2)
        try store.create(name: "Juan")
        let dad = try store.create(name: "Dad")
        #expect(throws: NutriFitError.self) { try store.rename(dad, to: "JUAN") }
        #expect(dad.name == "Dad")
        // Renaming a profile to its own name (different case) is allowed.
        try store.rename(dad, to: "DAD")
        #expect(dad.name == "DAD")
    }

    @Test func invalidRenameLeavesProfileUnchanged() throws {
        let stack = try TestStack()
        let store = ProfileStore(context: stack.context, maximumProfiles: 2)
        let profile = try store.create(name: "Juan")
        #expect(throws: NutriFitError.self) { try store.rename(profile, to: "   ") }
        #expect(try store.profile(id: profile.id)?.name == "Juan")
    }

    // MARK: Diary

    @Test func diaryEntryCreateReadUpdateDelete() throws {
        let stack = try TestStack()
        let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
        let diary = DiaryStore(context: stack.context, profileID: profile.id)

        let entry = try diary.add(name: "Toast", mealType: .breakfast, nutrients: toast, on: day)
        #expect(try diary.entries(on: day).map(\.name) == ["Toast"])
        #expect(try diary.entry(id: entry.id)?.nutrients == toast)

        let bigger = toast.scaled(by: 2)
        try diary.update(entry, name: "Two toasts", mealType: .snack, nutrients: bigger)
        let reloaded = try #require(try diary.entry(id: entry.id))
        #expect(reloaded.name == "Two toasts")
        #expect(reloaded.mealType == .snack)
        #expect(reloaded.nutrients == bigger)

        try diary.update(entry, name: "Two toasts", mealType: .snack, nutrients: bigger, day: day.adding(days: -1))
        #expect(try diary.entries(on: day).isEmpty)
        #expect(try diary.entries(on: day.adding(days: -1)).count == 1)

        try diary.delete(entry)
        #expect(try diary.count() == 0)
        #expect(throws: NutriFitError.notFound(item: "diary entry")) { try diary.delete(entry) }
    }

    @Test func diaryEntriesAreOrderedByDayMealAndTime() throws {
        let stack = try TestStack()
        let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
        let diary = DiaryStore(context: stack.context, profileID: profile.id)
        try diary.add(name: "Dinner 1", mealType: .dinner, nutrients: toast, on: day)
        try diary.add(name: "Breakfast 1", mealType: .breakfast, nutrients: toast, on: day)
        try diary.add(name: "Previous day", mealType: .dinner, nutrients: toast, on: day.adding(days: -1))
        try diary.add(name: "Breakfast 2", mealType: .breakfast, nutrients: toast, on: day)

        let week = try diary.entries(from: day.adding(days: -6), through: day)
        #expect(week.map(\.name) == ["Previous day", "Breakfast 1", "Breakfast 2", "Dinner 1"])
        #expect(try diary.entries(on: day).map(\.name) == ["Breakfast 1", "Breakfast 2", "Dinner 1"])
    }

    @Test func invalidDiaryInputIsRejectedWithoutSaving() throws {
        let stack = try TestStack()
        let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
        let diary = DiaryStore(context: stack.context, profileID: profile.id)
        #expect(throws: NutriFitError.self) {
            try diary.add(name: " ", mealType: .lunch, nutrients: toast, on: day)
        }
        #expect(throws: NutriFitError.self) {
            try diary.add(name: "Bad", mealType: .lunch, nutrients: Nutrients(energyKcal: -5, protein: 0, carbohydrates: 0, fat: 0), on: day)
        }
        #expect(try diary.count() == 0)
    }

    // MARK: Water

    @Test func waterCreateReadUpdateDelete() throws {
        let stack = try TestStack()
        let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
        let water = WaterStore(context: stack.context, profileID: profile.id)

        let glass = try water.add(milliliters: 250, on: day)
        try water.add(milliliters: 500, on: day)
        try water.add(milliliters: 330, on: day.adding(days: 1))
        #expect(try water.total(on: day) == 750)
        #expect(try water.entries(on: day).count == 2)

        try water.update(glass, milliliters: 300)
        #expect(try water.total(on: day) == 800)

        try water.delete(glass)
        #expect(try water.total(on: day) == 500)
        #expect(try water.count() == 2)
        #expect(throws: NutriFitError.self) { try water.add(milliliters: 0, on: day) }
    }

    // MARK: Library

    @Test func recipeCreateReadUpdateDelete() throws {
        let stack = try TestStack()
        let recipes = RecipeStore(context: stack.context)

        let stew = try recipes.create(RecipeDraft(title: "Lentil stew", notes: "Family recipe"))
        try recipes.create(RecipeDraft(title: "apple pie"))
        #expect(try recipes.allRecipes().map(\.title) == ["apple pie", "Lentil stew"])

        try recipes.update(stew, with: RecipeDraft(title: "Lentil stew with chorizo", notes: ""))
        #expect(try recipes.recipe(id: stew.id)?.title == "Lentil stew with chorizo")
        #expect(stew.updatedAt >= stew.createdAt)

        try recipes.delete(stew)
        #expect(try recipes.count() == 1)
        #expect(throws: NutriFitError.notFound(item: "recipe")) { try recipes.delete(stew) }
        #expect(throws: NutriFitError.self) { try recipes.create(RecipeDraft(title: "  ")) }
    }
}
#endif
