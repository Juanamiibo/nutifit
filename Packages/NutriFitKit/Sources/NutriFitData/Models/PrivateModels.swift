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

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

/// One food, recipe or meal logged in the diary.
///
/// The nutrients are a *snapshot* of what was eaten, taken when it was logged. If a
/// shared recipe is later edited or deleted by the other user, past diary days do
/// not change. (Phase 4 adds the quantity and a reference to the source item.)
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
#endif
