#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 9: a backup restores the profile, diary, water and recipes on a new iPhone.
@MainActor
@Suite("Backup", .serialized)
struct BackupTests {
    private let day = DayKey(rawValue: 20261207)!

    @Test func backupRestoresEverythingOnANewIPhone() throws {
        // Old iPhone.
        let old = try TestStack()
        let profiles = ProfileStore(context: old.context)
        let juan = try profiles.create(name: "Juan")
        try profiles.updateGoals(juan, goal: .muscleGain, targets: NutritionTargets(energyKcal: 2600, protein: 150), preferences: "high protein", dislikedFoods: "olives")
        try profiles.updateWater(juan, enabled: true, goalMl: 2500)
        try profiles.updateNotifications(juan, settings: NotificationSettings(mealReminders: true))
        let stew = try RecipeStore(context: old.context).create(RecipeDraft(
            title: "Lentejas", meals: [.lunch], servings: 4,
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 1800, protein: 100, carbohydrates: 240, fat: 40), basis: .wholeRecipe)
        ))
        let diary = DiaryStore(context: old.context, profileID: juan.id)
        try diary.log(.recipe(id: stew.id, title: stew.title, perServing: stew.facts.nutritionPerServing!, status: nil), name: "Lentejas", quantity: 1.5, unit: "serving", mealType: .lunch, on: day)
        try WaterStore(context: old.context, profileID: juan.id).add(milliliters: 500, on: day)

        let file = try BackupService(context: old.context).makeBackup(of: juan).encoded()

        // New iPhone with an empty profile.
        let new = try TestStack()
        let fresh = try ProfileStore(context: new.context).create(name: "Juan")
        let backup = try NutriFitBackup.decoded(from: file)
        let result = try BackupService(context: new.context).restore(backup, into: fresh)
        #expect(result.diary == 1)
        #expect(result.water == 1)
        #expect(result.recipesAdded == 1)

        #expect(fresh.goal == .muscleGain)
        #expect(fresh.targets == NutritionTargets(energyKcal: 2600, protein: 150))
        #expect(fresh.dislikedList == ["olives"])
        #expect(fresh.waterTrackingEnabled && fresh.waterGoalMl == 2500)
        #expect(fresh.notificationSettings.mealReminders)
        let restored = try #require(try DiaryStore(context: new.context, profileID: fresh.id).entries(on: day).first)
        #expect(restored.nutrients.energyKcal == 675)
        #expect(restored.amountText == "1.5 servings")
        try DiaryStore(context: new.context, profileID: fresh.id).changeAmount(restored, quantity: 2, unit: "serving")
        #expect(restored.nutrients.energyKcal == 900, "The source came back too, so amounts can be changed")
        #expect(try WaterStore(context: new.context, profileID: fresh.id).total(on: day) == 500)
        #expect(try RecipeStore(context: new.context).recipe(id: stew.id)?.title == "Lentejas")
    }

    @Test func restoringNeverOverwritesExistingRecipes() throws {
        let stack = try TestStack()
        let juan = try ProfileStore(context: stack.context).create(name: "Juan")
        let recipe = try RecipeStore(context: stack.context).create(RecipeDraft(title: "Current", servings: 2))
        let backup = try BackupService(context: stack.context).makeBackup(of: juan)
        var draft = recipe.draft
        draft.servings = 6
        try RecipeStore(context: stack.context).update(recipe, with: draft)

        let result = try BackupService(context: stack.context).restore(backup, into: juan)
        #expect(result.recipesAdded == 0)
        #expect(recipe.servings == 6)
    }

    @Test func otherFilesAreRejected() {
        #expect(throws: NutriFitError.self) { try NutriFitBackup.decoded(from: Data("{\"hello\": 1}".utf8)) }
    }
}
#endif
