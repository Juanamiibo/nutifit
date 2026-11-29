import Foundation
import SwiftData

// MARK: - Private store
//
// Everything in this file lives in the PRIVATE store (`Private.store`). When iCloud
// backup is on, SwiftData mirrors it to the user's own CloudKit *private* database
// (container `iCloud.<bundle id>`). It is never written to the shared library zone,
// so the other person can never see it.
//
// CloudKit mirroring rules respected here: every property has a default or is
// optional, no unique constraints, no cross-store relationships. Rows belonging to
// a profile carry a `profileID` and every query filters by it.

@Model
final class Profile {
    var id: UUID = UUID()
    var name: String = ""
    var goalRaw: String = NutritionGoal.maintenance.rawValue
    var calorieTarget: Double?
    var proteinTarget: Double?
    var carbohydrateTarget: Double?
    var fatTarget: Double?
    var waterTrackingEnabled: Bool = false
    var waterTargetMl: Double?
    var dietaryPreferences: [String] = []
    var dislikedFoods: [String] = []
    var notificationSettingsData: Data?
    var createdAt: Date = Date()

    init(name: String) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
    }

    var goal: NutritionGoal {
        get { NutritionGoal(rawValue: goalRaw) ?? .maintenance }
        set { goalRaw = newValue.rawValue }
    }

    var notificationSettings: NotificationSettings {
        get { notificationSettingsData.flatMap { try? CoreJSON.decode(NotificationSettings.self, from: $0) } ?? NotificationSettings() }
        set { notificationSettingsData = try? CoreJSON.encode(newValue) }
    }

    func target(for nutrient: Nutrient) -> Double? {
        let value: Double?
        switch nutrient {
        case .energy: value = calorieTarget
        case .protein: value = proteinTarget
        case .carbohydrates: value = carbohydrateTarget
        case .fat: value = fatTarget
        }
        guard let value, value > 0 else { return nil }
        return value
    }

    /// Targets as `Macros` (missing ones as 0) for notification context.
    var targetMacros: Macros? {
        guard calorieTarget != nil || proteinTarget != nil || carbohydrateTarget != nil || fatTarget != nil else { return nil }
        return Macros(energyKcal: calorieTarget ?? 0, protein: proteinTarget ?? 0, carbohydrates: carbohydrateTarget ?? 0, fat: fatTarget ?? 0)
    }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

/// One logged food, recipe portion, custom meal or quick add.
/// Nutrition is a snapshot taken when logging, so editing a recipe later never rewrites history.
@Model
final class DiaryEntry {
    var id: UUID = UUID()
    var profileID: UUID = UUID()
    /// Start of the local day the entry belongs to.
    var day: Date = Date()
    /// "yyyy-MM-dd" of `day` in the time zone used when logging.
    var dayKey: String = ""
    var loggedAt: Date = Date()
    var mealRaw: String = MealType.breakfast.rawValue
    var name: String = ""
    var quantity: Double = 1
    var unitRaw: String = MeasurementUnit.serving.rawValue
    var energyKcal: Double = 0
    var protein: Double = 0
    var carbohydrates: Double = 0
    var fat: Double = 0
    var statusRaw: String = NutritionStatus.complete.rawValue
    /// JSON `LoggedItem` used to recompute nutrition when the amount is edited.
    var itemData: Data?
    var note: String?

    init(profileID: UUID, loggedAt: Date, meal: MealType, name: String, quantity: Double, unit: MeasurementUnit,
         macros: Macros, status: NutritionStatus, item: LoggedItem?, calendar: Calendar = .current) {
        self.id = UUID()
        self.profileID = profileID
        self.loggedAt = loggedAt
        self.day = calendar.startOfDay(for: loggedAt)
        self.dayKey = DayKey.key(for: loggedAt, calendar: calendar)
        self.mealRaw = meal.rawValue
        self.name = name
        self.quantity = quantity
        self.unitRaw = unit.rawValue
        self.macros = macros
        self.statusRaw = status.rawValue
        self.itemData = item.flatMap { try? CoreJSON.encode($0) }
    }

    var meal: MealType {
        get { MealType(rawValue: mealRaw) ?? .snack }
        set { mealRaw = newValue.rawValue }
    }

    var unit: MeasurementUnit { MeasurementUnit(rawValue: unitRaw) ?? .serving }

    var status: NutritionStatus { NutritionStatus(rawValue: statusRaw) ?? .partial }

    var item: LoggedItem? { itemData.flatMap { try? CoreJSON.decode(LoggedItem.self, from: $0) } }

    var macros: Macros {
        get { Macros(energyKcal: energyKcal, protein: protein, carbohydrates: carbohydrates, fat: fat) }
        set {
            energyKcal = newValue.energyKcal
            protein = newValue.protein
            carbohydrates = newValue.carbohydrates
            fat = newValue.fat
        }
    }

    var amountDescription: String { unit.format(quantity) }
}

@Model
final class WaterEntry {
    var id: UUID = UUID()
    var profileID: UUID = UUID()
    var day: Date = Date()
    var dayKey: String = ""
    var loggedAt: Date = Date()
    var milliliters: Double = 0

    init(profileID: UUID, milliliters: Double, loggedAt: Date, calendar: Calendar = .current) {
        self.id = UUID()
        self.profileID = profileID
        self.milliliters = milliliters
        self.loggedAt = loggedAt
        self.day = calendar.startOfDay(for: loggedAt)
        self.dayKey = DayKey.key(for: loggedAt, calendar: calendar)
    }
}

/// A reusable combination of foods/recipes ("My usual breakfast").
@Model
final class CustomMeal {
    var id: UUID = UUID()
    var profileID: UUID = UUID()
    var name: String = ""
    var componentsData: Data?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(profileID: UUID, name: String, components: [MealComponent]) {
        self.id = UUID()
        self.profileID = profileID
        self.name = name
        self.createdAt = Date()
        self.updatedAt = Date()
        self.components = components
    }

    var components: [MealComponent] {
        get { componentsData.flatMap { try? CoreJSON.decode([MealComponent].self, from: $0) } ?? [] }
        set { componentsData = try? CoreJSON.encode(newValue); updatedAt = Date() }
    }

    var loggedItem: LoggedItem { .customMeal(id: id, name: name, components: components) }
}

/// A food created by the user with manually entered values (per 100 g / 100 ml).
@Model
final class CustomFood {
    var id: UUID = UUID()
    var name: String = ""
    var foodData: Data?
    var createdAt: Date = Date()

    init(food: FoodItem) {
        self.id = UUID()
        self.createdAt = Date()
        self.name = food.name
        self.food = food
    }

    var food: FoodItem? {
        get { foodData.flatMap { try? CoreJSON.decode(FoodItem.self, from: $0) } }
        set { foodData = try? CoreJSON.encode(newValue); name = newValue?.name ?? name }
    }
}

/// Favorites are personal: stored per profile, referencing a library recipe by id.
@Model
final class FavoriteRecipe {
    var id: UUID = UUID()
    var profileID: UUID = UUID()
    var recipeID: UUID = UUID()
    var createdAt: Date = Date()

    init(profileID: UUID, recipeID: UUID) {
        self.id = UUID()
        self.profileID = profileID
        self.recipeID = recipeID
        self.createdAt = Date()
    }
}

/// A creator the user follows manually (no automatic tracking or notifications).
@Model
final class CreatorProfile {
    var id: UUID = UUID()
    var profileID: UUID = UUID()
    var name: String = ""
    var platformRaw: String = SourcePlatform.instagram.rawValue
    var handle: String = ""
    var urlString: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    init(profileID: UUID, name: String, platform: SourcePlatform, handle: String, urlString: String, notes: String = "") {
        self.id = UUID()
        self.profileID = profileID
        self.name = name
        self.platformRaw = platform.rawValue
        self.handle = handle
        self.urlString = urlString
        self.notes = notes
        self.createdAt = Date()
    }

    var platform: SourcePlatform {
        get { SourcePlatform(rawValue: platformRaw) ?? .website }
        set { platformRaw = newValue.rawValue }
    }

    var url: URL? { SourceLinkClassifier.url(from: urlString) }
}
