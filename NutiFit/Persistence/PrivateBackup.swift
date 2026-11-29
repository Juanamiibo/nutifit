import Foundation
import SwiftData

/// Complete copy of this iPhone's PRIVATE data (all profiles on this iPhone).
/// Written as JSON to a folder the user chooses — never to the shared library.
struct PrivateBackup: Codable, Equatable {
    static let currentFormat = 1

    struct ProfileRecord: Codable, Equatable {
        var id: UUID, name: String, goalRaw: String
        var calorieTarget: Double?, proteinTarget: Double?, carbohydrateTarget: Double?, fatTarget: Double?
        var waterTrackingEnabled: Bool, waterTargetMl: Double?
        var dietaryPreferences: [String], dislikedFoods: [String]
        var notificationSettingsData: Data?, createdAt: Date
    }
    struct DiaryRecord: Codable, Equatable {
        var id: UUID, profileID: UUID, day: Date, dayKey: String, loggedAt: Date, mealRaw: String, name: String
        var quantity: Double, unitRaw: String, energyKcal: Double, protein: Double, carbohydrates: Double, fat: Double
        var statusRaw: String, itemData: Data?, note: String?
    }
    struct WaterRecord: Codable, Equatable {
        var id: UUID, profileID: UUID, day: Date, dayKey: String, loggedAt: Date, milliliters: Double
    }
    struct CustomMealRecord: Codable, Equatable {
        var id: UUID, profileID: UUID, name: String, componentsData: Data?, createdAt: Date, updatedAt: Date
    }
    struct CustomFoodRecord: Codable, Equatable {
        var id: UUID, name: String, foodData: Data?, createdAt: Date
    }
    struct FavoriteRecord: Codable, Equatable {
        var id: UUID, profileID: UUID, recipeID: UUID, createdAt: Date
    }
    struct CreatorRecord: Codable, Equatable {
        var id: UUID, profileID: UUID, name: String, platformRaw: String, handle: String, urlString: String, notes: String, createdAt: Date
    }

    var format: Int
    var exportedAt: Date
    var profiles: [ProfileRecord]
    var diary: [DiaryRecord]
    var water: [WaterRecord]
    var customMeals: [CustomMealRecord]
    var customFoods: [CustomFoodRecord]
    var favorites: [FavoriteRecord]
    var creators: [CreatorRecord]

    struct RestoreSummary: Equatable {
        var profiles = 0, diaryEntries = 0, waterEntries = 0, otherItems = 0
        var total: Int { profiles + diaryEntries + waterEntries + otherItems }
    }

    // MARK: Export

    @MainActor
    static func make(from context: ModelContext, at date: Date = Date()) throws -> PrivateBackup {
        PrivateBackup(
            format: currentFormat,
            exportedAt: date,
            profiles: try context.fetch(FetchDescriptor<Profile>()).map {
                ProfileRecord(id: $0.id, name: $0.name, goalRaw: $0.goalRaw, calorieTarget: $0.calorieTarget, proteinTarget: $0.proteinTarget,
                              carbohydrateTarget: $0.carbohydrateTarget, fatTarget: $0.fatTarget, waterTrackingEnabled: $0.waterTrackingEnabled,
                              waterTargetMl: $0.waterTargetMl, dietaryPreferences: $0.dietaryPreferences, dislikedFoods: $0.dislikedFoods,
                              notificationSettingsData: $0.notificationSettingsData, createdAt: $0.createdAt)
            },
            diary: try context.fetch(FetchDescriptor<DiaryEntry>()).map {
                DiaryRecord(id: $0.id, profileID: $0.profileID, day: $0.day, dayKey: $0.dayKey, loggedAt: $0.loggedAt, mealRaw: $0.mealRaw,
                            name: $0.name, quantity: $0.quantity, unitRaw: $0.unitRaw, energyKcal: $0.energyKcal, protein: $0.protein,
                            carbohydrates: $0.carbohydrates, fat: $0.fat, statusRaw: $0.statusRaw, itemData: $0.itemData, note: $0.note)
            },
            water: try context.fetch(FetchDescriptor<WaterEntry>()).map {
                WaterRecord(id: $0.id, profileID: $0.profileID, day: $0.day, dayKey: $0.dayKey, loggedAt: $0.loggedAt, milliliters: $0.milliliters)
            },
            customMeals: try context.fetch(FetchDescriptor<CustomMeal>()).map {
                CustomMealRecord(id: $0.id, profileID: $0.profileID, name: $0.name, componentsData: $0.componentsData, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
            },
            customFoods: try context.fetch(FetchDescriptor<CustomFood>()).map {
                CustomFoodRecord(id: $0.id, name: $0.name, foodData: $0.foodData, createdAt: $0.createdAt)
            },
            favorites: try context.fetch(FetchDescriptor<FavoriteRecipe>()).map {
                FavoriteRecord(id: $0.id, profileID: $0.profileID, recipeID: $0.recipeID, createdAt: $0.createdAt)
            },
            creators: try context.fetch(FetchDescriptor<CreatorProfile>()).map {
                CreatorRecord(id: $0.id, profileID: $0.profileID, name: $0.name, platformRaw: $0.platformRaw, handle: $0.handle,
                              urlString: $0.urlString, notes: $0.notes, createdAt: $0.createdAt)
            }
        )
    }

    func encoded() throws -> Data { try CoreJSON.encode(self) }

    static func decode(_ data: Data) throws -> PrivateBackup {
        let backup: PrivateBackup
        do { backup = try CoreJSON.decode(PrivateBackup.self, from: data) } catch {
            throw AppError.importFailed("This file isn’t a NutiFit backup.")
        }
        guard backup.format <= currentFormat else {
            throw AppError.importFailed("This backup was made by a newer version of NutiFit. Update the app first.")
        }
        return backup
    }

    // MARK: Restore

    /// Adds every item that isn't already on this iPhone (matched by id).
    /// Never overwrites or deletes existing data. At most 2 profiles are kept.
    @MainActor
    func restore(into context: ModelContext) throws -> RestoreSummary {
        var summary = RestoreSummary()
        let existingProfiles = try context.fetch(FetchDescriptor<Profile>())
        var profileIDs = Set(existingProfiles.map(\.id))
        for record in profiles where !profileIDs.contains(record.id) {
            guard profileIDs.count < ProfileRepository.maximumProfiles else { break }
            let profile = Profile(name: record.name)
            profile.id = record.id
            profile.goalRaw = record.goalRaw
            profile.calorieTarget = record.calorieTarget
            profile.proteinTarget = record.proteinTarget
            profile.carbohydrateTarget = record.carbohydrateTarget
            profile.fatTarget = record.fatTarget
            profile.waterTrackingEnabled = record.waterTrackingEnabled
            profile.waterTargetMl = record.waterTargetMl
            profile.dietaryPreferences = record.dietaryPreferences
            profile.dislikedFoods = record.dislikedFoods
            profile.notificationSettingsData = record.notificationSettingsData
            profile.createdAt = record.createdAt
            context.insert(profile)
            profileIDs.insert(record.id)
            summary.profiles += 1
        }

        // Only data of profiles that exist on this iPhone is restored.
        let diaryIDs = Set(try context.fetch(FetchDescriptor<DiaryEntry>()).map(\.id))
        for record in diary where !diaryIDs.contains(record.id) && profileIDs.contains(record.profileID) {
            let entry = DiaryEntry(profileID: record.profileID, loggedAt: record.loggedAt, meal: MealType(rawValue: record.mealRaw) ?? .snack,
                                   name: record.name, quantity: record.quantity, unit: MeasurementUnit(rawValue: record.unitRaw) ?? .serving,
                                   macros: Macros(energyKcal: record.energyKcal, protein: record.protein, carbohydrates: record.carbohydrates, fat: record.fat),
                                   status: NutritionStatus(rawValue: record.statusRaw) ?? .partial, item: nil)
            entry.id = record.id
            entry.day = record.day
            entry.dayKey = record.dayKey
            entry.itemData = record.itemData
            entry.note = record.note
            context.insert(entry)
            summary.diaryEntries += 1
        }

        let waterIDs = Set(try context.fetch(FetchDescriptor<WaterEntry>()).map(\.id))
        for record in water where !waterIDs.contains(record.id) && profileIDs.contains(record.profileID) {
            let entry = WaterEntry(profileID: record.profileID, milliliters: record.milliliters, loggedAt: record.loggedAt)
            entry.id = record.id
            entry.day = record.day
            entry.dayKey = record.dayKey
            context.insert(entry)
            summary.waterEntries += 1
        }

        let mealIDs = Set(try context.fetch(FetchDescriptor<CustomMeal>()).map(\.id))
        for record in customMeals where !mealIDs.contains(record.id) && profileIDs.contains(record.profileID) {
            let meal = CustomMeal(profileID: record.profileID, name: record.name, components: [])
            meal.id = record.id
            meal.componentsData = record.componentsData
            meal.createdAt = record.createdAt
            meal.updatedAt = record.updatedAt
            context.insert(meal)
            summary.otherItems += 1
        }

        let foodIDs = Set(try context.fetch(FetchDescriptor<CustomFood>()).map(\.id))
        for record in customFoods where !foodIDs.contains(record.id) {
            guard let data = record.foodData, let food = try? CoreJSON.decode(FoodItem.self, from: data) else { continue }
            let custom = CustomFood(food: food)
            custom.id = record.id
            custom.createdAt = record.createdAt
            context.insert(custom)
            summary.otherItems += 1
        }

        let favoriteIDs = Set(try context.fetch(FetchDescriptor<FavoriteRecipe>()).map(\.id))
        for record in favorites where !favoriteIDs.contains(record.id) && profileIDs.contains(record.profileID) {
            let favorite = FavoriteRecipe(profileID: record.profileID, recipeID: record.recipeID)
            favorite.id = record.id
            favorite.createdAt = record.createdAt
            context.insert(favorite)
            summary.otherItems += 1
        }

        let creatorIDs = Set(try context.fetch(FetchDescriptor<CreatorProfile>()).map(\.id))
        for record in creators where !creatorIDs.contains(record.id) && profileIDs.contains(record.profileID) {
            let creator = CreatorProfile(profileID: record.profileID, name: record.name, platform: SourcePlatform(rawValue: record.platformRaw) ?? .website,
                                         handle: record.handle, urlString: record.urlString, notes: record.notes)
            creator.id = record.id
            creator.createdAt = record.createdAt
            context.insert(creator)
            summary.otherItems += 1
        }

        try context.save()
        return summary
    }
}
