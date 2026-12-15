#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Creates, renames and deletes profiles.
@MainActor
public struct ProfileStore {
    private let context: ModelContext
    private let maximumProfiles: Int

    /// - Parameter maximumProfiles: the app allows one profile per iPhone; tests
    ///   pass more to check that personal data of two profiles never mixes.
    public init(context: ModelContext, maximumProfiles: Int = ProfileRules.maximumProfiles) {
        self.context = context
        self.maximumProfiles = maximumProfiles
    }

    /// All profiles, oldest first.
    public func allProfiles() throws -> [Profile] {
        let descriptor = FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.name)])
        return try context.fetchOrThrow(descriptor, "load the profiles")
    }

    public func profile(id: UUID) throws -> Profile? {
        var descriptor = FetchDescriptor<Profile>(predicate: #Predicate<Profile> { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetchOrThrow(descriptor, "load the profile").first
    }

    @discardableResult
    public func create(name: String) throws -> Profile {
        let existing = try allProfiles()
        guard existing.count < maximumProfiles else {
            throw NutriFitError.limitReached(
                reason: maximumProfiles == 1
                    ? "This iPhone already has a profile. Each person uses NutriFit on their own iPhone."
                    : "NutriFit supports up to \(maximumProfiles) profiles."
            )
        }
        let validName = try ProfileRules.validatedName(name, existingNames: existing.map(\.name))
        let profile = Profile(name: validName)
        context.insert(profile)
        try context.saveOrRollback("create the profile")
        return profile
    }

    public func rename(_ profile: Profile, to name: String) throws {
        try ensureExists(profile)
        let others = try allProfiles().filter { $0.id != profile.id }.map(\.name)
        let validName = try ProfileRules.validatedName(name, existingNames: others)
        profile.name = validName
        try context.saveOrRollback("rename the profile")
    }

    /// Saves the goal, targets and food preferences of one profile.
    public func updateGoals(
        _ profile: Profile,
        goal: GoalType,
        targets: NutritionTargets,
        preferences: String,
        dislikedFoods: String
    ) throws {
        try ensureExists(profile)
        let valid = try targets.validated()
        profile.goalRaw = goal.rawValue
        profile.targetKcal = valid.energyKcal
        profile.targetProtein = valid.protein
        profile.targetCarbohydrates = valid.carbohydrates
        profile.targetFat = valid.fat
        profile.preferences = preferences.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.dislikedFoods = FoodPreferences.items(dislikedFoods).joined(separator: ", ")
        try context.saveOrRollback("save the goals")
    }

    /// Turns water tracking on or off and sets the daily water goal.
    public func updateWater(_ profile: Profile, enabled: Bool, goalMl: Double) throws {
        try ensureExists(profile)
        guard goalMl.isFinite, (250...10_000).contains(goalMl) else {
            throw NutriFitError.invalidInput(field: "Water goal", reason: "Use a value from 250 to 10000 ml.")
        }
        profile.waterTrackingEnabled = enabled
        profile.waterGoalMl = goalMl
        try context.saveOrRollback("save the water settings")
    }

    /// Saves the reminder settings and meal times of the profile.
    public func updateNotifications(_ profile: Profile, settings: NotificationSettings) throws {
        try ensureExists(profile)
        profile.notificationSettingsJSON = settings.encoded()
        try context.saveOrRollback("save the notification settings")
    }

    /// Deletes the profile together with all of its personal data (diary, water and plan).
    /// Shared library recipes are not affected.
    public func delete(_ profile: Profile) throws {
        try ensureExists(profile)
        let ownerID = profile.id
        let diary = try context.fetchOrThrow(
            FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == ownerID }),
            "delete the profile"
        )
        let water = try context.fetchOrThrow(
            FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == ownerID }),
            "delete the profile"
        )
        let plan = try context.fetchOrThrow(
            FetchDescriptor<PlannedMeal>(predicate: #Predicate<PlannedMeal> { $0.profileID == ownerID }),
            "delete the profile"
        )
        let checks = try context.fetchOrThrow(
            FetchDescriptor<ShoppingCheck>(predicate: #Predicate<ShoppingCheck> { $0.profileID == ownerID }),
            "delete the profile"
        )
        for meal in plan {
            context.delete(meal)
        }
        for check in checks {
            context.delete(check)
        }
        for entry in diary {
            context.delete(entry)
        }
        for entry in water {
            context.delete(entry)
        }
        context.delete(profile)
        try context.saveOrRollback("delete the profile")
    }

    private func ensureExists(_ profile: Profile) throws {
        guard profile.modelContext != nil, !profile.isDeleted, try self.profile(id: profile.id) != nil else {
            throw NutriFitError.notFound(item: "profile")
        }
    }
}
#endif
