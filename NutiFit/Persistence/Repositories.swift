import Foundation
import SwiftData

/// What the recipe repository needs from the sync layer. Lets tests run without a shared folder.
@MainActor
protocol LibrarySyncing: AnyObject {
    /// The library changed on this iPhone; sync it to the shared folder soon.
    func libraryChanged()
}

/// Sync stub for tests and previews. Counts change notifications.
@MainActor
final class LocalOnlyLibrarySync: LibrarySyncing {
    private(set) var changeCount = 0
    func libraryChanged() { changeCount += 1 }
}

// MARK: - Recipes

/// The only code that writes recipes. Every save produces a new version
/// (version vector incremented for this iPhone); every deletion leaves a tombstone,
/// so changes can be merged with the other iPhone through the shared folder.
@MainActor
struct RecipeRepository {
    let context: ModelContext
    let sync: LibrarySyncing
    var deviceID: String = AppConfiguration.installationID

    func allRecipes() throws -> [Recipe] {
        try context.fetch(FetchDescriptor<Recipe>(sortBy: [SortDescriptor(\.title)]))
    }

    func recipe(id: UUID) -> Recipe? {
        var descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Creates a recipe in the (shared) library. Validation errors are thrown.
    @discardableResult
    func create(_ content: RecipeContent) throws -> Recipe {
        try validate(content)
        let version = RecipeVersion.edit(of: nil, id: UUID(), content: content, at: Date(), device: deviceID)
        let recipe = Recipe(version: version)
        context.insert(recipe)
        try context.save()
        sync.libraryChanged()
        return recipe
    }

    func update(_ recipe: Recipe, with content: RecipeContent) throws {
        try validate(content)
        recipe.apply(RecipeVersion.edit(of: recipe.version, id: recipe.id, content: content, at: Date(), device: deviceID))
        try context.save()
        sync.libraryChanged()
    }

    /// Deletes the recipe on both iPhones (after UI confirmation) and removes the
    /// local favorites that pointed to it. Diary entries keep their own snapshot.
    func delete(_ recipe: Recipe) throws {
        let id = recipe.id
        let deletion = RecipeVersion.edit(of: recipe.version, id: id, content: nil, at: Date(), device: deviceID)
        let favorites = try context.fetch(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate { $0.recipeID == id }))
        for favorite in favorites { context.delete(favorite) }
        context.delete(recipe)
        context.insert(RecipeTombstone(version: deletion))
        try context.save()
        sync.libraryChanged()
    }

    func duplicateCandidates(for content: RecipeContent, excluding id: UUID? = nil) -> [DuplicateCandidate] {
        let library = ((try? allRecipes()) ?? []).filter { $0.id != id }.map(\.fingerprint)
        return DuplicateDetector.candidates(for: RecipeFingerprint(id: id ?? UUID(), content: content), in: library)
    }

    // MARK: Favorites (private, per profile)

    func favoriteIDs(profileID: UUID) -> Set<UUID> {
        let favorites = (try? context.fetch(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate { $0.profileID == profileID }))) ?? []
        return Set(favorites.map(\.recipeID))
    }

    func isFavorite(_ recipeID: UUID, profileID: UUID) -> Bool {
        favoriteIDs(profileID: profileID).contains(recipeID)
    }

    func toggleFavorite(_ recipeID: UUID, profileID: UUID) throws {
        let existing = try context.fetch(FetchDescriptor<FavoriteRecipe>(
            predicate: #Predicate { $0.profileID == profileID && $0.recipeID == recipeID }
        ))
        if existing.isEmpty {
            context.insert(FavoriteRecipe(profileID: profileID, recipeID: recipeID))
        } else {
            for favorite in existing { context.delete(favorite) }
        }
        try context.save()
    }

    private func validate(_ content: RecipeContent) throws {
        if let first = content.validationErrors.first { throw AppError.validation(first) }
    }
}

// MARK: - Diary

@MainActor
struct DiaryRepository {
    let context: ModelContext
    var calendar: Calendar = .current

    @discardableResult
    func log(_ item: LoggedItem, name: String? = nil, quantity: Double, unit: MeasurementUnit, meal: MealType,
             at date: Date, profileID: UUID) throws -> DiaryEntry {
        let nutrition = NutritionEngine.portion(of: item, quantity: quantity, unit: unit)
        guard let macros = nutrition.macros else {
            throw AppError.validation(nutrition.issue?.message ?? "This amount can’t be calculated.")
        }
        let entry = DiaryEntry(
            profileID: profileID, loggedAt: date, meal: meal,
            name: name ?? item.displayName, quantity: quantity, unit: unit,
            macros: macros, status: nutrition.status, item: item, calendar: calendar
        )
        context.insert(entry)
        try context.save()
        return entry
    }

    /// Changes amount, meal or time. Nutrition is recomputed from the stored snapshot.
    func update(_ entry: DiaryEntry, quantity: Double, unit: MeasurementUnit, meal: MealType, at date: Date) throws {
        if let item = entry.item {
            let nutrition = NutritionEngine.portion(of: item, quantity: quantity, unit: unit)
            guard let macros = nutrition.macros else {
                throw AppError.validation(nutrition.issue?.message ?? "This amount can’t be calculated.")
            }
            entry.macros = macros
            entry.statusRaw = nutrition.status.rawValue
        }
        entry.quantity = quantity
        entry.unitRaw = unit.rawValue
        entry.meal = meal
        entry.loggedAt = date
        entry.day = calendar.startOfDay(for: date)
        entry.dayKey = DayKey.key(for: date, calendar: calendar)
        try context.save()
    }

    func delete(_ entry: DiaryEntry) throws {
        context.delete(entry)
        try context.save()
    }

    func entries(profileID: UUID, in interval: DateInterval) -> [DiaryEntry] {
        let start = interval.start, end = interval.end
        let descriptor = FetchDescriptor<DiaryEntry>(
            predicate: #Predicate { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
            sortBy: [SortDescriptor(\.loggedAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func water(profileID: UUID, in interval: DateInterval) -> [WaterEntry] {
        let start = interval.start, end = interval.end
        let descriptor = FetchDescriptor<WaterEntry>(
            predicate: #Predicate { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
            sortBy: [SortDescriptor(\.loggedAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func totals(profileID: UUID, on date: Date) -> Macros {
        let interval = NutritionAggregator.dayInterval(containing: date, calendar: calendar)
        return Macros.sum(entries(profileID: profileID, in: interval).map(\.macros))
    }

    /// Something this profile logged recently, with the amount used last time,
    /// so it can be logged again in one or two taps.
    struct RecentItem: Identifiable {
        var item: LoggedItem
        var name: String
        var quantity: Double
        var unit: MeasurementUnit
        var lastMacros: Macros
        var id: String
    }

    /// Distinct items logged by this profile, most recent first.
    func recentItems(profileID: UUID, limit: Int = 15) -> [RecentItem] {
        var descriptor = FetchDescriptor<DiaryEntry>(
            predicate: #Predicate { $0.profileID == profileID },
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 300
        var seen = Set<String>()
        var result: [RecentItem] = []
        for entry in (try? context.fetch(descriptor)) ?? [] {
            guard let item = entry.item else { continue }
            let key: String
            switch item {
            case .food(let food): key = "food:" + food.id
            case .recipe(let snapshot): key = "recipe:" + snapshot.recipeID.uuidString
            case .customMeal(let id, _, _): key = "meal:" + id.uuidString
            case .quickAdd: key = "quick:" + entry.name.lowercased()
            }
            guard seen.insert(key).inserted else { continue }
            result.append(RecentItem(item: item, name: entry.name, quantity: entry.quantity, unit: entry.unit, lastMacros: entry.macros, id: key))
            if result.count == limit { break }
        }
        return result
    }

    func series(profileID: UUID, in interval: DateInterval) -> [DaySummary] {
        let items = entries(profileID: profileID, in: interval).map { LoggedNutrition(date: $0.loggedAt, macros: $0.macros, status: $0.status) }
        let waterItems = water(profileID: profileID, in: interval).map { (date: $0.loggedAt, milliliters: $0.milliliters) }
        return NutritionAggregator.dailySeries(items: items, water: waterItems, in: interval, calendar: calendar)
    }

    // MARK: Water

    @discardableResult
    func addWater(_ milliliters: Double, at date: Date, profileID: UUID) throws -> WaterEntry {
        guard milliliters.isFinite, milliliters > 0, milliliters <= 5000 else {
            throw AppError.validation("Enter an amount between 1 and 5000 ml.")
        }
        let entry = WaterEntry(profileID: profileID, milliliters: milliliters, loggedAt: date, calendar: calendar)
        context.insert(entry)
        try context.save()
        return entry
    }

    func delete(_ entry: WaterEntry) throws {
        context.delete(entry)
        try context.save()
    }

    // MARK: Custom meals

    @discardableResult
    func saveCustomMeal(name: String, components: [MealComponent], profileID: UUID, existing: CustomMeal? = nil) throws -> CustomMeal {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppError.validation("Enter a name for the meal.") }
        guard !components.isEmpty else { throw AppError.validation("Add at least one item to the meal.") }
        if let existing {
            existing.name = trimmed
            existing.components = components
            try context.save()
            return existing
        }
        let meal = CustomMeal(profileID: profileID, name: trimmed, components: components)
        context.insert(meal)
        try context.save()
        return meal
    }

    /// Turns the entries of one meal into reusable components.
    func components(from entries: [DiaryEntry]) -> [MealComponent] {
        entries.map { entry in
            MealComponent(item: entry.item ?? .quickAdd(entry.macros), quantity: entry.quantity, unit: entry.unit)
        }
    }
}

// MARK: - Profiles

@MainActor
struct ProfileRepository {
    static let maximumProfiles = 2
    let context: ModelContext

    func allProfiles() -> [Profile] {
        (try? context.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    @discardableResult
    func create(name: String, goal: NutritionGoal = .maintenance) throws -> Profile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppError.validation("Enter a name for the profile.") }
        guard allProfiles().count < Self.maximumProfiles else {
            throw AppError.validation("NutiFit supports \(Self.maximumProfiles) profiles.")
        }
        let profile = Profile(name: trimmed)
        profile.goal = goal
        context.insert(profile)
        try context.save()
        return profile
    }

    /// Deletes a profile and EVERYTHING that belongs to it (diary, water, favorites,
    /// custom meals, creators). Recipes in the shared library are not affected.
    func delete(_ profile: Profile) throws {
        let id = profile.id
        // Objects are deleted one by one so SwiftData tracks every deletion.
        try deleteAll(FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == id }))
        try deleteAll(FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == id }))
        try deleteAll(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate<FavoriteRecipe> { $0.profileID == id }))
        try deleteAll(FetchDescriptor<CustomMeal>(predicate: #Predicate<CustomMeal> { $0.profileID == id }))
        try deleteAll(FetchDescriptor<CreatorProfile>(predicate: #Predicate<CreatorProfile> { $0.profileID == id }))
        context.delete(profile)
        try context.save()
    }

    private func deleteAll<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws {
        for object in try context.fetch(descriptor) {
            context.delete(object)
        }
    }

    /// Validates and stores the reference targets. NutiFit never computes them.
    func updateTargets(_ profile: Profile, goal: NutritionGoal, calories: Double?, protein: Double?, carbohydrates: Double?, fat: Double?) throws {
        func check(_ value: Double?, _ name: String, max: Double) throws -> Double? {
            guard let value else { return nil }
            guard value.isFinite, value >= 0, value <= max else {
                throw AppError.validation("\(name) must be between 0 and \(Int(max)).")
            }
            return value == 0 ? nil : value
        }
        let checkedCalories = try check(calories, "Daily Calories", max: 10_000)
        let checkedProtein = try check(protein, "Daily Protein", max: 1_000)
        let checkedCarbohydrates = try check(carbohydrates, "Daily Carbohydrates", max: 1_500)
        let checkedFat = try check(fat, "Daily Fat", max: 1_000)
        profile.goal = goal
        profile.calorieTarget = checkedCalories
        profile.proteinTarget = checkedProtein
        profile.carbohydrateTarget = checkedCarbohydrates
        profile.fatTarget = checkedFat
        try context.save()
    }
}
