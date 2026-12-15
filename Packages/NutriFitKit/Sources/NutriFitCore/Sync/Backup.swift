import Foundation

/// A complete backup of one iPhone: the profile with its private data, and the
/// recipe library. Saved as one JSON file wherever the user chooses (for example
/// a private iCloud Drive folder) and restored from the app.
public struct NutriFitBackup: Codable, Sendable, Equatable {
    public static let formatVersion = 1

    public struct ProfileData: Codable, Sendable, Equatable {
        public var name: String
        public var goal: String
        public var targets: NutritionTargets
        public var preferences: String
        public var dislikedFoods: String
        public var waterTrackingEnabled: Bool
        public var waterGoalMl: Double
        public var notifications: NotificationSettings

        public init(name: String, goal: String, targets: NutritionTargets, preferences: String, dislikedFoods: String,
                    waterTrackingEnabled: Bool, waterGoalMl: Double, notifications: NotificationSettings) {
            self.name = name
            self.goal = goal
            self.targets = targets
            self.preferences = preferences
            self.dislikedFoods = dislikedFoods
            self.waterTrackingEnabled = waterTrackingEnabled
            self.waterGoalMl = waterGoalMl
            self.notifications = notifications
        }
    }

    public struct DiaryItem: Codable, Sendable, Equatable {
        public var id: UUID
        public var day: Int
        public var meal: String
        public var name: String
        public var quantity: Double?
        public var unit: String?
        public var source: DiaryItemSource?
        public var nutrients: Nutrients
        public var status: String
        public var createdAt: Date

        public init(id: UUID, day: Int, meal: String, name: String, quantity: Double?, unit: String?,
                    source: DiaryItemSource?, nutrients: Nutrients, status: String, createdAt: Date) {
            self.id = id
            self.day = day
            self.meal = meal
            self.name = name
            self.quantity = quantity
            self.unit = unit
            self.source = source
            self.nutrients = nutrients
            self.status = status
            self.createdAt = createdAt
        }
    }

    public struct WaterItem: Codable, Sendable, Equatable {
        public var id: UUID
        public var day: Int
        public var milliliters: Double
        public var loggedAt: Date

        public init(id: UUID, day: Int, milliliters: Double, loggedAt: Date) {
            self.id = id
            self.day = day
            self.milliliters = milliliters
            self.loggedAt = loggedAt
        }
    }

    public struct PlanItem: Codable, Sendable, Equatable {
        public var id: UUID
        public var day: Int
        public var meal: String
        public var recipeID: UUID
        public var recipeTitle: String
        public var servings: Int
        public var createdAt: Date

        public init(id: UUID, day: Int, meal: String, recipeID: UUID, recipeTitle: String, servings: Int, createdAt: Date) {
            self.id = id
            self.day = day
            self.meal = meal
            self.recipeID = recipeID
            self.recipeTitle = recipeTitle
            self.servings = servings
            self.createdAt = createdAt
        }
    }

    public var format: Int
    public var createdAt: Date
    public var profile: ProfileData
    public var diary: [DiaryItem]
    public var water: [WaterItem]
    public var recipes: [SharedRecipe]
    /// Nil in backups made before the meal plan existed.
    public var plan: [PlanItem]?

    public init(createdAt: Date, profile: ProfileData, diary: [DiaryItem], water: [WaterItem], recipes: [SharedRecipe], plan: [PlanItem]? = nil) {
        self.format = NutriFitBackup.formatVersion
        self.createdAt = createdAt
        self.profile = profile
        self.diary = diary
        self.water = water
        self.recipes = recipes
        self.plan = plan
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decoded(from data: Data) throws -> NutriFitBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup: NutriFitBackup
        do {
            backup = try decoder.decode(NutriFitBackup.self, from: data)
        } catch {
            throw NutriFitError.invalidInput(field: "Backup", reason: "This file is not a NutriFit backup.")
        }
        guard backup.format <= formatVersion else {
            throw NutriFitError.invalidInput(field: "Backup", reason: "Made by a newer version of NutriFit. Update the app first.")
        }
        return backup
    }

    /// "NutriFit Backup 2026-12-07"
    public static func suggestedFileName(on day: DayKey) -> String {
        "NutriFit Backup \(day.description)"
    }
}
