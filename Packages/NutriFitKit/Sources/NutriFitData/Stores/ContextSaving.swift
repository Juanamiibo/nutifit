#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

extension ModelContext {
    /// Saves pending changes. On failure the changes are rolled back, so the
    /// in-memory objects match what is on disk, and a `NutriFitError` is thrown.
    func saveOrRollback(_ operation: String) throws {
        do {
            try save()
        } catch {
            rollback()
            throw NutriFitError(error, operation: operation)
        }
    }

    /// Runs a fetch, converting failures into `NutriFitError`.
    func fetchOrThrow<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, _ operation: String) throws -> [T] {
        do {
            return try fetch(descriptor)
        } catch {
            throw NutriFitError(error, operation: operation)
        }
    }

    func countOrThrow<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, _ operation: String) throws -> Int {
        do {
            return try fetchCount(descriptor)
        } catch {
            throw NutriFitError(error, operation: operation)
        }
    }
}
#endif
