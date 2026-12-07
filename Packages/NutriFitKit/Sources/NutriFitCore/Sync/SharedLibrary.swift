import Foundation

/// How many times each iPhone has changed a recipe: {deviceID: count}.
/// Comparing two vectors tells whether one version includes the other or both
/// changed independently (a conflict).
public struct VersionVector: Hashable, Codable, Sendable {
    public var counts: [String: Int]

    public init(_ counts: [String: Int] = [:]) {
        self.counts = counts
    }

    public enum Order: Equatable, Sendable {
        case equal
        /// `self` includes every change of the other (and more).
        case newer
        /// The other includes every change of `self` (and more).
        case older
        /// Each has changes the other lacks.
        case concurrent
    }

    public func compare(with other: VersionVector) -> Order {
        var greater = false
        var smaller = false
        for device in Set(counts.keys).union(other.counts.keys) {
            let mine = counts[device] ?? 0
            let theirs = other.counts[device] ?? 0
            if mine > theirs { greater = true }
            if mine < theirs { smaller = true }
        }
        switch (greater, smaller) {
        case (false, false): return .equal
        case (true, false): return .newer
        case (false, true): return .older
        case (true, true): return .concurrent
        }
    }

    /// One more change by `device`.
    public func incremented(by device: String) -> VersionVector {
        var copy = self
        copy.counts[device, default: 0] += 1
        return copy
    }

    /// Every change of both.
    public func merged(with other: VersionVector) -> VersionVector {
        VersionVector(counts.merging(other.counts, uniquingKeysWith: max))
    }
}

/// One ingredient in the shared file.
public struct SharedIngredient: Hashable, Codable, Sendable {
    public var quantity: Double?
    public var unit: String?
    public var name: String
    public var food: Food?

    public init(quantity: Double?, unit: String?, name: String, food: Food?) {
        self.quantity = quantity
        self.unit = unit
        self.name = name
        self.food = food
    }
}

/// A recipe as written to the shared iCloud Drive folder: one JSON file per
/// recipe. A deleted recipe keeps its file with `deleted = true` (a tombstone)
/// so the other iPhone deletes it too instead of bringing it back.
public struct SharedRecipe: Hashable, Codable, Sendable, Identifiable {
    public static let formatVersion = 1

    public var format: Int
    public var id: UUID
    public var version: VersionVector
    public var modifiedAt: Date
    public var modifiedBy: String
    public var deleted: Bool

    public var title: String
    public var summary: String
    public var meals: [String]
    public var servings: Int
    public var prepMinutes: Int?
    public var prepMethod: String?
    public var ingredients: [SharedIngredient]
    public var instructions: String
    public var nutrition: RecipeNutrition?
    public var nutritionSource: String
    public var calculationStatus: String?
    public var source: String
    public var notes: String
    public var isFavorite: Bool
    /// JPEG, base64 in the JSON.
    public var imageData: Data?

    public init(
        id: UUID, version: VersionVector, modifiedAt: Date, modifiedBy: String, deleted: Bool = false,
        title: String = "", summary: String = "", meals: [String] = [], servings: Int = 1,
        prepMinutes: Int? = nil, prepMethod: String? = nil, ingredients: [SharedIngredient] = [],
        instructions: String = "", nutrition: RecipeNutrition? = nil, nutritionSource: String = "manual",
        calculationStatus: String? = nil, source: String = "", notes: String = "", isFavorite: Bool = false,
        imageData: Data? = nil
    ) {
        self.format = SharedRecipe.formatVersion
        self.id = id
        self.version = version
        self.modifiedAt = modifiedAt
        self.modifiedBy = modifiedBy
        self.deleted = deleted
        self.title = title
        self.summary = summary
        self.meals = meals
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.prepMethod = prepMethod
        self.ingredients = ingredients
        self.instructions = instructions
        self.nutrition = nutrition
        self.nutritionSource = nutritionSource
        self.calculationStatus = calculationStatus
        self.source = source
        self.notes = notes
        self.isFavorite = isFavorite
        self.imageData = imageData
    }

    /// File name in the shared folder.
    public static func fileName(for id: UUID) -> String { "recipe-\(id.uuidString).json" }

    public static func id(fromFileName name: String) -> UUID? {
        guard name.hasPrefix("recipe-"), name.hasSuffix(".json") else { return nil }
        return UUID(uuidString: String(name.dropFirst(7).dropLast(5)))
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decoded(from data: Data) throws -> SharedRecipe {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let recipe = try decoder.decode(SharedRecipe.self, from: data)
        guard recipe.format <= formatVersion else {
            throw NutriFitError.invalidInput(field: "Shared recipe", reason: "Written by a newer version of NutriFit. Update the app.")
        }
        return recipe
    }
}

/// The local state of one recipe as seen by the sync.
public struct LocalSyncState: Hashable, Sendable {
    public var id: UUID
    /// Version last written to or read from the folder (nil = never synced).
    public var base: VersionVector?
    /// Changed on this iPhone since the last sync.
    public var changed: Bool
    /// Deleted on this iPhone (a tombstone waiting to be written).
    public var deleted: Bool

    public init(id: UUID, base: VersionVector?, changed: Bool, deleted: Bool = false) {
        self.id = id
        self.base = base
        self.changed = changed
        self.deleted = deleted
    }
}

/// What to do with one recipe during a sync.
public enum SyncAction: Hashable, Sendable {
    /// New on the other iPhone: create it here.
    case importRemote(UUID)
    /// Changed only on the other iPhone: apply its version here.
    case applyRemote(UUID)
    /// Changed only here (or new here): write it to the folder.
    case export(UUID)
    /// Deleted on the other iPhone and unchanged here: delete it here.
    case deleteLocal(UUID)
    /// Deleted here: write the tombstone.
    case exportDeletion(UUID)
    /// Changed on both iPhones: the user chooses; nothing is overwritten.
    case conflict(UUID)
    /// Deleted on the other iPhone but edited here: the edit wins and is written
    /// back (no work is lost); the user is told.
    case keepEditedDeletedElsewhere(UUID)
}

/// Decides the sync actions from the local states and the folder contents.
public enum SyncPlanner {
    public static func plan(local: [LocalSyncState], remote: [SharedRecipe]) -> [SyncAction] {
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, b in
            a.version.compare(with: b.version) == .older ? b : a
        })
        var actions: [SyncAction] = []
        var seen = Set<UUID>()

        for state in local {
            seen.insert(state.id)
            guard let theirs = remoteByID[state.id] else {
                // Not in the folder yet.
                if state.deleted {
                    if state.base != nil { actions.append(.exportDeletion(state.id)) }
                } else if state.changed || state.base == nil {
                    actions.append(.export(state.id))
                }
                continue
            }
            let remoteChanged = state.base.map { theirs.version.compare(with: $0) != .equal } ?? true

            if state.deleted {
                if theirs.deleted { continue }
                // Deleted here; if the other iPhone edited it meanwhile, its edit wins.
                actions.append(remoteChanged ? .applyRemote(state.id) : .exportDeletion(state.id))
                continue
            }
            switch (remoteChanged, state.changed) {
            case (false, false):
                break
            case (false, true):
                actions.append(.export(state.id))
            case (true, false):
                actions.append(theirs.deleted ? .deleteLocal(state.id) : .applyRemote(state.id))
            case (true, true):
                actions.append(theirs.deleted ? .keepEditedDeletedElsewhere(state.id) : .conflict(state.id))
            }
        }

        for theirs in remote where !seen.contains(theirs.id) && !theirs.deleted {
            actions.append(.importRemote(theirs.id))
        }
        return actions
    }
}
