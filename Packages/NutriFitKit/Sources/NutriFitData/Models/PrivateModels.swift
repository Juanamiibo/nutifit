#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

// MARK: - Private store
//
// Models in this file live in the *private* store (Private.store). They are never
// shared with the other Apple account.
//
// Every personal record carries the `profileID` of its owner as a plain attribute.
// Personal data is only read and written through the profile-scoped stores
// (`DiaryStore`, `WaterStore`), which add that ID to every query and check it on
// every change. A plain attribute (instead of a relationship) keeps predicates
// simple and reliable and works the same with CloudKit later.

@Model
public final class Profile {
    public var id: UUID = UUID()
    public var name: String = ""
    public var createdAt: Date = Date()
    /// `GoalType.rawValue`.
    public var goalRaw: String = GoalType.maintenance.rawValue
    /// Daily targets typed by the user; nil = not set.
    public var targetKcal: Double?
    public var targetProtein: Double?
    public var targetCarbohydrates: Double?
    public var targetFat: Double?
    /// Free text, for example "vegetarian, high protein".
    public var preferences: String = ""
    /// Comma-separated foods this person does not like.
    public var dislikedFoods: String = ""
    /// Water tracking is optional.
    public var waterTrackingEnabled: Bool = false
    public var waterGoalMl: Double = 2000
    /// JSON of `NotificationSettings` (reminders and meal times); nil = defaults.
    public var notificationSettingsJSON: Data?

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }

    public var goal: GoalType {
        GoalType(rawValue: goalRaw) ?? .maintenance
    }

    public var targets: NutritionTargets {
        NutritionTargets(energyKcal: targetKcal, protein: targetProtein, carbohydrates: targetCarbohydrates, fat: targetFat)
    }

    public var dislikedList: [String] {
        FoodPreferences.items(dislikedFoods)
    }

    public var notificationSettings: NotificationSettings {
        NotificationSettings.decoded(from: notificationSettingsJSON)
    }
}

/// One food, recipe or meal logged in the diary.
///
/// The nutrients are a *snapshot* of what was eaten, taken when it was logged. If a
/// shared recipe is later edited or deleted by the other user, past diary days do
/// not change. The source (food, recipe or custom meal) is stored too, so the amount
/// can be changed later and the nutrients recalculated from it.
@Model
public final class DiaryEntry {
    public var id: UUID = UUID()
    public var profileID: UUID = UUID()
    /// `DayKey.rawValue` (yyyymmdd) of the day this entry belongs to.
    public var dayValue: Int = 0
    /// `MealType.rawValue`.
    public var mealTypeRaw: String = MealType.breakfast.rawValue
    public var name: String = ""
    public var energyKcal: Double = 0
    public var protein: Double = 0
    public var carbohydrates: Double = 0
    public var fat: Double = 0
    /// Amount eaten, in `unit` (see `DiaryUnit`). Nil for entries without a source.
    public var quantity: Double?
    public var unit: String?
    /// JSON of the `DiaryItemSource` this entry was logged from.
    public var sourceJSON: Data?
    /// `CalculationStatus.rawValue` of the nutrients (complete, estimated, partial).
    public var statusRaw: String = CalculationStatus.complete.rawValue
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(
        id: UUID = UUID(),
        profileID: UUID,
        day: DayKey,
        mealType: MealType,
        name: String,
        nutrients: Nutrients,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.profileID = profileID
        self.dayValue = day.rawValue
        self.mealTypeRaw = mealType.rawValue
        self.name = name
        self.energyKcal = nutrients.energyKcal
        self.protein = nutrients.protein
        self.carbohydrates = nutrients.carbohydrates
        self.fat = nutrients.fat
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var day: DayKey? {
        DayKey(rawValue: dayValue)
    }

    /// Unknown raw values (written by a future version) fall back to breakfast
    /// rather than hiding the entry.
    public var mealType: MealType {
        MealType(rawValue: mealTypeRaw) ?? .breakfast
    }

    public var nutrients: Nutrients {
        Nutrients(energyKcal: energyKcal, protein: protein, carbohydrates: carbohydrates, fat: fat)
    }

    public var source: DiaryItemSource? {
        sourceJSON.flatMap { try? JSONDecoder().decode(DiaryItemSource.self, from: $0) }
    }

    public var status: CalculationStatus {
        CalculationStatus(rawValue: statusRaw) ?? .complete
    }

    /// "150 g", "1 serving", or nil when the entry has no amount.
    public var amountText: String? {
        guard let quantity, let unit else { return nil }
        return DiaryLogging.amountText(quantity: quantity, unit: unit)
    }

    public var line: DiaryLine {
        DiaryLine(mealType: mealType, nutrients: nutrients, status: status)
    }

    func setNutrients(_ nutrients: Nutrients) {
        energyKcal = nutrients.energyKcal
        protein = nutrients.protein
        carbohydrates = nutrients.carbohydrates
        fat = nutrients.fat
    }
}

/// Water drunk at one moment. Kept apart from nutrition: it never adds calories.
@Model
public final class WaterEntry {
    public var id: UUID = UUID()
    public var profileID: UUID = UUID()
    public var dayValue: Int = 0
    public var milliliters: Double = 0
    public var loggedAt: Date = Date()

    public init(id: UUID = UUID(), profileID: UUID, day: DayKey, milliliters: Double, loggedAt: Date = Date()) {
        self.id = id
        self.profileID = profileID
        self.dayValue = day.rawValue
        self.milliliters = milliliters
        self.loggedAt = loggedAt
    }

    public var day: DayKey? {
        DayKey(rawValue: dayValue)
    }
}

/// A recipe planned for a meal of a day. The plan is private, like the diary;
/// the recipe is in the library and is looked up by ID.
@Model
public final class PlannedMeal {
    public var id: UUID = UUID()
    public var profileID: UUID = UUID()
    /// `DayKey.rawValue`.
    public var dayValue: Int = 0
    /// `MealType.rawValue`.
    public var mealTypeRaw: String = MealType.dinner.rawValue
    public var recipeID: UUID = UUID()
    /// Title when it was planned, shown if the recipe is deleted later.
    public var recipeTitle: String = ""
    /// Servings to cook; 0 = leftovers (see `PlanRules`).
    public var servings: Int = 1
    public var createdAt: Date = Date()

    public init(
        id: UUID = UUID(), profileID: UUID, day: DayKey, mealType: MealType,
        recipeID: UUID, recipeTitle: String, servings: Int, createdAt: Date = Date()
    ) {
        self.id = id
        self.profileID = profileID
        self.dayValue = day.rawValue
        self.mealTypeRaw = mealType.rawValue
        self.recipeID = recipeID
        self.recipeTitle = recipeTitle
        self.servings = servings
        self.createdAt = createdAt
    }

    public var day: DayKey? {
        DayKey(rawValue: dayValue)
    }

    public var mealType: MealType {
        MealType(rawValue: mealTypeRaw) ?? .dinner
    }
}

/// An item of a week's shopping list ticked as bought. The list itself is never
/// stored: it is always calculated from the plan.
@Model
public final class ShoppingCheck {
    public var id: UUID = UUID()
    public var profileID: UUID = UUID()
    /// `PlanWeek.start.rawValue`.
    public var weekValue: Int = 0
    /// `ShoppingItem.key`.
    public var itemKey: String = ""
    /// Amount when it was ticked: if the plan changes it, the item is to buy again.
    public var amountText: String = ""

    public init(profileID: UUID, week: PlanWeek, item: ShoppingItem) {
        self.profileID = profileID
        self.weekValue = week.start.rawValue
        self.itemKey = item.key
        self.amountText = item.amountText
    }
}

extension Sequence where Element == ShoppingCheck {
    /// Whether `item` is ticked, with the amount it has now.
    public func covers(_ item: ShoppingItem) -> Bool {
        contains { $0.itemKey == item.key && $0.amountText == item.amountText }
    }
}
#endif
