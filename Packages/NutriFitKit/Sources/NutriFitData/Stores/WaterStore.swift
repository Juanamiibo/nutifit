#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// Reads and writes the water records of **one** profile (same scoping rules as `DiaryStore`).
@MainActor
public struct WaterStore {
    public let profileID: UUID
    private let context: ModelContext

    public init(context: ModelContext, profileID: UUID) {
        self.context = context
        self.profileID = profileID
    }

    /// Records of one day, in the order they were logged.
    public func entries(on day: DayKey) throws -> [WaterEntry] {
        let owner = profileID
        let value = day.rawValue
        let descriptor = FetchDescriptor<WaterEntry>(
            predicate: #Predicate<WaterEntry> { $0.profileID == owner && $0.dayValue == value },
            sortBy: [SortDescriptor(\.loggedAt)]
        )
        return try context.fetchOrThrow(descriptor, "load the water records")
    }

    /// Total millilitres drunk on `day`.
    public func total(on day: DayKey) throws -> Double {
        try entries(on: day).reduce(0) { $0 + $1.milliliters }
    }

    public func count() throws -> Int {
        let owner = profileID
        return try context.countOrThrow(
            FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.profileID == owner }),
            "count the water records"
        )
    }

    @discardableResult
    public func add(milliliters: Double, on day: DayKey, at time: Date = Date()) throws -> WaterEntry {
        let amount = try WaterRules.validatedAmount(milliliters)
        let entry = WaterEntry(profileID: profileID, day: day, milliliters: amount, loggedAt: time)
        context.insert(entry)
        try context.saveOrRollback("save the water record")
        return entry
    }

    public func update(_ entry: WaterEntry, milliliters: Double) throws {
        try ensureOwned(entry)
        entry.milliliters = try WaterRules.validatedAmount(milliliters)
        try context.saveOrRollback("update the water record")
    }

    public func delete(_ entry: WaterEntry) throws {
        try ensureOwned(entry)
        context.delete(entry)
        try context.saveOrRollback("delete the water record")
    }

    /// The record must be live, stored, and belong to this store's profile.
    /// Liveness is checked first so a deleted object's attributes are never read.
    private func ensureOwned(_ entry: WaterEntry) throws {
        guard entry.modelContext != nil, !entry.isDeleted, entry.profileID == profileID else {
            throw NutriFitError.notFound(item: "water record")
        }
        let owner = profileID
        let id = entry.id
        var descriptor = FetchDescriptor<WaterEntry>(predicate: #Predicate<WaterEntry> { $0.id == id && $0.profileID == owner })
        descriptor.fetchLimit = 1
        guard try context.fetchOrThrow(descriptor, "load the water record").first != nil else {
            throw NutriFitError.notFound(item: "water record")
        }
    }
}
#endif
