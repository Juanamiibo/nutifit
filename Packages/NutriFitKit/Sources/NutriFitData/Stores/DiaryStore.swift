#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Reads and writes the diary of **one** profile.
///
/// The profile is fixed when the store is created. Every query filters by it and
/// every change verifies it, so an entry of another profile can neither be read
/// nor modified through this store.
@MainActor
public struct DiaryStore {
    public let profileID: UUID
    private let context: ModelContext

    public init(context: ModelContext, profileID: UUID) {
        self.context = context
        self.profileID = profileID
    }

    /// Entries of one day, in meal order and then in the order they were logged.
    public func entries(on day: DayKey) throws -> [DiaryEntry] {
        try entries(from: day, through: day)
    }

    /// Entries between two days, both included.
    public func entries(from start: DayKey, through end: DayKey) throws -> [DiaryEntry] {
        let owner = profileID
        let lower = start.rawValue
        let upper = end.rawValue
        let descriptor = FetchDescriptor<DiaryEntry>(
            predicate: #Predicate<DiaryEntry> { $0.profileID == owner && $0.dayValue >= lower && $0.dayValue <= upper },
            sortBy: [SortDescriptor(\.dayValue), SortDescriptor(\.createdAt)]
        )
        let entries = try context.fetchOrThrow(descriptor, "load the diary")
        // Stable sort: day, then meal, then logging order.
        return entries.enumerated().sorted { lhs, rhs in
            if lhs.element.dayValue != rhs.element.dayValue {
                return lhs.element.dayValue < rhs.element.dayValue
            }
            if lhs.element.mealType.dayOrder != rhs.element.mealType.dayOrder {
                return lhs.element.mealType.dayOrder < rhs.element.mealType.dayOrder
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public func entry(id: UUID) throws -> DiaryEntry? {
        let owner = profileID
        var descriptor = FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.id == id && $0.profileID == owner })
        descriptor.fetchLimit = 1
        return try context.fetchOrThrow(descriptor, "load the diary entry").first
    }

    /// Number of entries this profile has logged in total.
    public func count() throws -> Int {
        let owner = profileID
        return try context.countOrThrow(
            FetchDescriptor<DiaryEntry>(predicate: #Predicate<DiaryEntry> { $0.profileID == owner }),
            "count the diary entries"
        )
    }

    @discardableResult
    public func add(name: String, mealType: MealType, nutrients: Nutrients, on day: DayKey) throws -> DiaryEntry {
        let validName = try DiaryRules.validatedName(name)
        let validNutrients = try Validation.validatedNutrients(nutrients)
        let entry = DiaryEntry(profileID: profileID, day: day, mealType: mealType, name: validName, nutrients: validNutrients)
        context.insert(entry)
        try context.saveOrRollback("save the diary entry")
        return entry
    }

    public func update(
        _ entry: DiaryEntry,
        name: String,
        mealType: MealType,
        nutrients: Nutrients,
        day: DayKey? = nil
    ) throws {
        try ensureOwned(entry)
        let validName = try DiaryRules.validatedName(name)
        let validNutrients = try Validation.validatedNutrients(nutrients)
        entry.name = validName
        entry.mealTypeRaw = mealType.rawValue
        entry.setNutrients(validNutrients)
        if let day {
            entry.dayValue = day.rawValue
        }
        entry.updatedAt = Date()
        try context.saveOrRollback("update the diary entry")
    }

    public func delete(_ entry: DiaryEntry) throws {
        try ensureOwned(entry)
        context.delete(entry)
        try context.saveOrRollback("delete the diary entry")
    }

    /// The entry must be live, stored, and belong to this store's profile.
    private func ensureOwned(_ entry: DiaryEntry) throws {
        guard entry.modelContext != nil, !entry.isDeleted, entry.profileID == profileID,
              try self.entry(id: entry.id) != nil else {
            throw NutriFitError.notFound(item: "diary entry")
        }
    }
}
#endif
