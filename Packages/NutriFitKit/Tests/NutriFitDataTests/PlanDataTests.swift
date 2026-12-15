#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// The weekly meal plan and its shopping list.
@MainActor
@Suite("Meal plan data", .serialized)
struct PlanDataTests {
    private let monday = DayKey(rawValue: 20261214)!
    private var week: PlanWeek { PlanWeek(containing: monday) }

    private func makeRecipe(_ title: String, servings: Int, _ ingredients: String, in stack: TestStack) throws -> Recipe {
        try RecipeStore(context: stack.context).create(RecipeDraft(
            title: title, servings: servings, ingredients: IngredientLineParser.parseList(ingredients)
        ))
    }

    @Test func aWeekIsPlannedChangedAndListedInOrder() throws {
        let stack = try TestStack()
        let juan = try ProfileStore(context: stack.context).create(name: "Juan")
        let plan = PlanStore(context: stack.context, profileID: juan.id)
        let pasta = try makeRecipe("Pasta", servings: 4, "200 g pasta", in: stack)

        let dinner = try plan.add(pasta, servings: 4, mealType: .dinner, on: monday)
        try plan.add(pasta, servings: 0, mealType: .lunch, on: monday.adding(days: 1))
        try plan.add(pasta, servings: 1, mealType: .breakfast, on: monday)
        try plan.add(pasta, servings: 2, mealType: .lunch, on: monday.adding(days: 7))
        #expect(try plan.meals(in: week).map(\.mealType) == [.breakfast, .dinner, .lunch], "Next week is not included")

        try plan.update(dinner, servings: 2, mealType: .lunch, day: monday.adding(days: 2))
        #expect(try plan.meals(in: week).map(\.dayValue) == [20261214, 20261215, 20261216])
        #expect(throws: NutriFitError.self) { try plan.add(pasta, servings: 99, mealType: .lunch, on: monday) }
        try plan.delete(dinner)
        #expect(try plan.meals(in: week).count == 2)
    }

    @Test func theShoppingListFollowsThePlanAndTheRecipes() throws {
        let stack = try TestStack()
        let juan = try ProfileStore(context: stack.context).create(name: "Juan")
        let plan = PlanStore(context: stack.context, profileID: juan.id)
        let recipes = RecipeStore(context: stack.context)
        let pasta = try makeRecipe("Pasta", servings: 4, "200 g chicken breast\n400 g pasta", in: stack)
        let wrap = try makeRecipe("Wrap", servings: 1, "150 g chicken breast", in: stack)
        let toast = try makeRecipe("Toast", servings: 1, "", in: stack)
        try plan.add(pasta, servings: 2, mealType: .lunch, on: monday)
        try plan.add(pasta, servings: 0, mealType: .lunch, on: monday.adding(days: 1))
        try plan.add(wrap, servings: 2, mealType: .dinner, on: monday)
        try plan.add(toast, servings: 1, mealType: .breakfast, on: monday)

        func current() throws -> (list: ShoppingList, notIncluded: [String]) {
            try plan.meals(in: week).shoppingList(recipes: try recipes.allRecipes())
        }
        #expect(try current().list.items.map(\.name) == ["Chicken breast", "Pasta"])
        #expect(try current().list.items.map(\.amountText) == ["400 g", "200 g"])
        #expect(try current().notIncluded == ["Toast"], "A recipe without ingredients is reported, not ignored")

        // A recipe deleted later stays in the plan by name.
        try recipes.delete(wrap)
        #expect(try current().list.items.first?.amountText == "100 g")
        #expect(try current().notIncluded == ["Toast", "Wrap"])
    }

    @Test func tickedItemsAreRememberedUntilTheAmountChanges() throws {
        let stack = try TestStack()
        let juan = try ProfileStore(context: stack.context).create(name: "Juan")
        let plan = PlanStore(context: stack.context, profileID: juan.id)
        let item = ShoppingItem(key: "pasta", name: "Pasta", amountText: "200 g", recipes: [])
        try plan.setChecked(item, true, in: week)
        try plan.setChecked(item, true, in: week)
        #expect(try plan.checks(in: week).count == 1)
        #expect(try plan.checks(in: week).covers(item))
        #expect(try plan.checks(in: week.next).isEmpty)

        let more = ShoppingItem(key: "pasta", name: "Pasta", amountText: "500 g", recipes: [])
        #expect(try !plan.checks(in: week).covers(more), "More is needed now: back to buy")
        try plan.setChecked(item, false, in: week)
        #expect(try plan.checks(in: week).isEmpty)
    }

    @Test func plansArePrivateToEachProfile() throws {
        let stack = try TestStack()
        let profiles = ProfileStore(context: stack.context, maximumProfiles: 2)
        let juan = try profiles.create(name: "Juan")
        let dad = try profiles.create(name: "Dad")
        let juanPlan = PlanStore(context: stack.context, profileID: juan.id)
        let dadPlan = PlanStore(context: stack.context, profileID: dad.id)
        let pasta = try makeRecipe("Pasta", servings: 1, "100 g pasta", in: stack)
        let meal = try dadPlan.add(pasta, servings: 1, mealType: .lunch, on: monday)
        try juanPlan.add(pasta, servings: 1, mealType: .lunch, on: monday)
        try juanPlan.setChecked(ShoppingItem(key: "pasta", name: "Pasta", amountText: "100 g", recipes: []), true, in: week)

        #expect(try dadPlan.checks(in: week).isEmpty)
        #expect(throws: NutriFitError.notFound(item: "planned meal")) { try juanPlan.delete(meal) }
        try profiles.delete(juan)
        #expect(try stack.context.fetchCount(FetchDescriptor<ShoppingCheck>()) == 0)
        #expect(try stack.context.fetchCount(FetchDescriptor<PlannedMeal>()) == 1)
        #expect(try dadPlan.meals(in: week).count == 1)
    }

    @Test func thePlanIsInTheBackup() throws {
        let old = try TestStack()
        let juan = try ProfileStore(context: old.context).create(name: "Juan")
        let pasta = try makeRecipe("Pasta", servings: 4, "400 g pasta", in: old)
        try PlanStore(context: old.context, profileID: juan.id).add(pasta, servings: 2, mealType: .dinner, on: monday)
        var backup = try NutriFitBackup.decoded(from: try BackupService(context: old.context).makeBackup(of: juan).encoded())

        let new = try TestStack()
        let fresh = try ProfileStore(context: new.context).create(name: "Juan")
        let plan = PlanStore(context: new.context, profileID: fresh.id)
        try BackupService(context: new.context).restore(backup, into: fresh)
        let meals = try plan.meals(in: week)
        #expect(meals.map(\.servings) == [2])
        #expect(meals.map(\.mealType) == [.dinner])
        #expect(meals.shoppingList(recipes: try RecipeStore(context: new.context).allRecipes()).list.items.map(\.amountText) == ["200 g"])

        // A backup made before the plan existed leaves the current plan alone.
        backup.plan = nil
        try BackupService(context: new.context).restore(backup, into: fresh)
        #expect(try plan.meals(in: week).count == 1)
    }

    @Test func thePlanSurvivesReopeningTheApp() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner: UUID
        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            let juan = try ProfileStore(context: stack.context).create(name: "Juan")
            owner = juan.id
            let pasta = try makeRecipe("Pasta", servings: 1, "100 g pasta", in: stack)
            try PlanStore(context: stack.context, profileID: owner).add(pasta, servings: 3, mealType: .lunch, on: monday)
        }
        let reopened = try TestStack(location: .onDisk(directory: directory))
        #expect(try PlanStore(context: reopened.context, profileID: owner).meals(in: week).map(\.servings) == [3])
    }
}
#endif
