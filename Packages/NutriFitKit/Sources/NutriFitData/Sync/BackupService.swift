#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Creates and restores `NutriFitBackup` files for this iPhone's profile.
@MainActor
public struct BackupService {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func makeBackup(of profile: Profile, at date: Date = Date()) throws -> NutriFitBackup {
        let owner = profile.id
        let diary = try context.fetchOrThrow(FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == owner }), "make the backup")
        let water = try context.fetchOrThrow(FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == owner }), "make the backup")
        let plan = try context.fetchOrThrow(FetchDescriptor<PlannedMeal>(predicate: #Predicate<PlannedMeal> { $0.profileID == owner }), "make the backup")
        let recipes = try RecipeStore(context: context).allRecipes()
        return NutriFitBackup(
            createdAt: date,
            profile: .init(
                name: profile.name,
                goal: profile.goalRaw,
                targets: profile.targets,
                preferences: profile.preferences,
                dislikedFoods: profile.dislikedFoods,
                waterTrackingEnabled: profile.waterTrackingEnabled,
                waterGoalMl: profile.waterGoalMl,
                notifications: profile.notificationSettings
            ),
            diary: diary.map {
                .init(id: $0.id, day: $0.dayValue, meal: $0.mealTypeRaw, name: $0.name, quantity: $0.quantity, unit: $0.unit,
                      source: $0.source, nutrients: $0.nutrients, status: $0.statusRaw, createdAt: $0.createdAt)
            },
            water: water.map { .init(id: $0.id, day: $0.dayValue, milliliters: $0.milliliters, loggedAt: $0.loggedAt) },
            recipes: recipes.map(Self.snapshot),
            plan: plan.map {
                .init(id: $0.id, day: $0.dayValue, meal: $0.mealTypeRaw, recipeID: $0.recipeID, recipeTitle: $0.recipeTitle,
                      servings: $0.servings, createdAt: $0.createdAt)
            }
        )
    }

    /// Replaces this profile's private data (settings, diary, water, plan) with the
    /// backup's, and adds the backup's recipes that this iPhone does not have.
    /// Existing recipes are never overwritten.
    @discardableResult
    public func restore(_ backup: NutriFitBackup, into profile: Profile) throws -> (diary: Int, water: Int, recipesAdded: Int) {
        let owner = profile.id
        for entry in try context.fetchOrThrow(FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == owner }), "restore the backup") {
            context.delete(entry)
        }
        for entry in try context.fetchOrThrow(FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == owner }), "restore the backup") {
            context.delete(entry)
        }

        let data = backup.profile
        profile.name = data.name
        profile.goalRaw = data.goal
        profile.targetKcal = data.targets.energyKcal
        profile.targetProtein = data.targets.protein
        profile.targetCarbohydrates = data.targets.carbohydrates
        profile.targetFat = data.targets.fat
        profile.preferences = data.preferences
        profile.dislikedFoods = data.dislikedFoods
        profile.waterTrackingEnabled = data.waterTrackingEnabled
        profile.waterGoalMl = data.waterGoalMl
        profile.notificationSettingsJSON = data.notifications.encoded()

        for item in backup.diary {
            guard let day = DayKey(rawValue: item.day) else { continue }
            let entry = DiaryEntry(id: item.id, profileID: owner, day: day, mealType: MealType(rawValue: item.meal) ?? .breakfast,
                                   name: item.name, nutrients: item.nutrients, createdAt: item.createdAt)
            entry.quantity = item.quantity
            entry.unit = item.unit
            entry.sourceJSON = try? item.source.map { try JSONEncoder().encode($0) }
            entry.statusRaw = item.status
            context.insert(entry)
        }
        for item in backup.water {
            guard let day = DayKey(rawValue: item.day) else { continue }
            context.insert(WaterEntry(id: item.id, profileID: owner, day: day, milliliters: item.milliliters, loggedAt: item.loggedAt))
        }

        if let plan = backup.plan {
            for meal in try context.fetchOrThrow(FetchDescriptor<PlannedMeal>(predicate: #Predicate<PlannedMeal> { $0.profileID == owner }), "restore the backup") {
                context.delete(meal)
            }
            for item in plan {
                guard let day = DayKey(rawValue: item.day) else { continue }
                context.insert(PlannedMeal(id: item.id, profileID: owner, day: day, mealType: MealType(rawValue: item.meal) ?? .dinner,
                                           recipeID: item.recipeID, recipeTitle: item.recipeTitle, servings: item.servings, createdAt: item.createdAt))
            }
        }

        let existing = Set(try RecipeStore(context: context).allRecipes().map(\.id))
        var added = 0
        for shared in backup.recipes where !existing.contains(shared.id) && !shared.deleted {
            let recipe = Recipe(id: shared.id)
            context.insert(recipe)
            Self.fill(recipe, from: shared, context: context)
            added += 1
        }
        try context.saveOrRollback("restore the backup")
        return (backup.diary.count, backup.water.count, added)
    }

    // MARK: Recipe snapshots

    static func snapshot(_ recipe: Recipe) -> SharedRecipe {
        SharedRecipe(
            id: recipe.id, version: recipe.syncBase ?? VersionVector(), modifiedAt: recipe.updatedAt, modifiedBy: "backup",
            title: recipe.title, summary: recipe.summary, meals: MealTags.sorted(recipe.meals).map(\.rawValue),
            servings: recipe.servings, prepMinutes: recipe.prepMinutes, prepMethod: recipe.prepMethodRaw,
            ingredients: recipe.sortedIngredients.map { SharedIngredient(quantity: $0.quantity, unit: $0.unit, name: $0.name, food: $0.food) },
            instructions: recipe.instructions, nutrition: recipe.nutrition, nutritionSource: recipe.nutritionSourceRaw,
            calculationStatus: recipe.calculationStatusRaw, source: recipe.source, notes: recipe.notes,
            isFavorite: recipe.isFavorite, imageData: recipe.imageData
        )
    }

    /// A restored recipe is new on this iPhone: it is shared at the next sync.
    static func fill(_ recipe: Recipe, from shared: SharedRecipe, context: ModelContext) {
        recipe.title = shared.title
        recipe.summary = shared.summary
        recipe.mealTagsRaw = MealTags.encode(Set(shared.meals.compactMap(MealType.init(rawValue:))))
        recipe.servings = shared.servings
        recipe.prepMinutes = shared.prepMinutes
        recipe.prepMethodRaw = shared.prepMethod
        recipe.instructions = shared.instructions
        recipe.energyKcal = shared.nutrition?.values.energyKcal
        recipe.protein = shared.nutrition?.values.protein
        recipe.carbohydrates = shared.nutrition?.values.carbohydrates
        recipe.fat = shared.nutrition?.values.fat
        recipe.nutritionBasisRaw = (shared.nutrition?.basis ?? .perServing).rawValue
        recipe.nutritionSourceRaw = shared.nutritionSource
        recipe.calculationStatusRaw = shared.calculationStatus
        recipe.source = shared.source
        recipe.notes = shared.notes
        recipe.isFavorite = shared.isFavorite
        recipe.imageData = shared.imageData
        let ingredients = shared.ingredients.enumerated().map { position, item in
            let ingredient = RecipeIngredient(line: IngredientLine(quantity: item.quantity, unit: item.unit, name: item.name), position: position)
            ingredient.foodJSON = try? item.food?.encoded()
            return ingredient
        }
        for ingredient in ingredients {
            context.insert(ingredient)
        }
        recipe.ingredients = ingredients
        recipe.syncChanged = true
    }
}
#endif
