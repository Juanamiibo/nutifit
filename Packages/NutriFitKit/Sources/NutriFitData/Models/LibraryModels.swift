#if canImport(SwiftData)
import Foundation
import SwiftData

// MARK: - Shared library store
//
// Models in this file live in the *library* store (Library.store). It is the only
// data that will ever be shared between the two Apple accounts (Phase 9).
// Nothing here may reference a profile.
//
// Phase 1 defines the identity and bookkeeping fields. Phase 2 adds the full recipe
// content (description, ingredients, servings, categories, favourites, ...).
//
// All properties have default values and there are no unique constraints, so the
// model stays compatible with CloudKit-backed storage later.

@Model
public final class Recipe {
    /// Stable identifier, also used to match the recipe across devices.
    public var id: UUID = UUID()
    public var title: String = ""
    public var notes: String = ""
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(id: UUID = UUID(), title: String, notes: String = "", createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}
#endif
