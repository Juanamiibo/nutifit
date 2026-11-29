import Foundation

/// A version vector: one counter per device that has edited the item.
/// Lets two iPhones tell whether one edit was made "on top of" another or whether
/// they edited concurrently (e.g. both offline), without trusting clocks.
public struct VersionVector: Codable, Hashable, Sendable {
    public private(set) var counters: [String: Int]

    public init(_ counters: [String: Int] = [:]) {
        self.counters = counters.filter { $0.value > 0 }
    }

    public enum Ordering: Equatable, Sendable {
        case equal
        /// `self` is an ancestor of the other.
        case before
        /// `self` descends from the other.
        case after
        case concurrent
    }

    /// The vector after one more edit on `device`.
    public func incremented(for device: String) -> VersionVector {
        var copy = counters
        copy[device, default: 0] += 1
        return VersionVector(copy)
    }

    /// Pointwise maximum: a version that has seen both.
    public func merged(with other: VersionVector) -> VersionVector {
        VersionVector(counters.merging(other.counters, uniquingKeysWith: max))
    }

    public func compare(_ other: VersionVector) -> Ordering {
        var less = false, greater = false
        for key in Set(counters.keys).union(other.counters.keys) {
            let a = counters[key] ?? 0, b = other.counters[key] ?? 0
            if a < b { less = true }
            if a > b { greater = true }
        }
        switch (less, greater) {
        case (false, false): return .equal
        case (true, false): return .before
        case (false, true): return .after
        case (true, true): return .concurrent
        }
    }
}

/// One version of a recipe in the shared library. `content == nil` is a deletion.
public struct RecipeVersion: Codable, Hashable, Sendable {
    public var id: UUID
    public var content: RecipeContent?
    public var vector: VersionVector
    public var modifiedAt: Date
    /// Installation that made this edit.
    public var modifiedBy: String

    public init(id: UUID, content: RecipeContent?, vector: VersionVector, modifiedAt: Date, modifiedBy: String) {
        self.id = id
        self.content = content
        self.vector = vector
        self.modifiedAt = modifiedAt
        self.modifiedBy = modifiedBy
    }

    public var isDeleted: Bool { content == nil }

    /// A new local edit (or deletion, with `content == nil`) on top of `previous`.
    public static func edit(of previous: RecipeVersion?, id: UUID, content: RecipeContent?, at date: Date, device: String) -> RecipeVersion {
        RecipeVersion(
            id: id,
            content: content,
            vector: (previous?.vector ?? VersionVector()).incremented(for: device),
            modifiedAt: date,
            modifiedBy: device
        )
    }
}

/// File stored in the shared folder: `devices/<device>/<recipe id>.json`.
public struct LibraryRecipeFile: Codable, Hashable, Sendable {
    public static let currentFormat = 1
    public var format: Int
    public var recipe: RecipeVersion

    public init(recipe: RecipeVersion) {
        self.format = Self.currentFormat
        self.recipe = recipe
    }

    public func encoded() throws -> Data { try CoreJSON.encode(self) }

    public static func decode(_ data: Data) throws -> LibraryRecipeFile {
        let file = try CoreJSON.decode(LibraryRecipeFile.self, from: data)
        guard file.format <= currentFormat else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Library file from a newer NutiFit version")) }
        return file
    }
}

/// Merges the versions of one recipe found on this iPhone and in the shared folder.
///
/// Deterministic: both iPhones reach exactly the same result from the same files,
/// so they converge without writing back and forth.
///
/// * If one version descends from all others, it wins.
/// * Concurrent versions (both edited while apart): an edit beats a deletion; among
///   edits the most recent `modifiedAt` wins (tie → device id). Every other edited
///   version is kept as a separate "conflicted copy" recipe whose id is derived from
///   the losing version, so both iPhones create the very same copy.
public enum LibraryMerge {

    public struct Outcome: Hashable, Sendable {
        /// The version this iPhone should hold.
        public var head: RecipeVersion
        /// Recipes to create to preserve losing concurrent edits.
        public var conflictCopies: [RecipeVersion]
    }

    public static func merge(local: RecipeVersion?, remotes: [RecipeVersion]) -> Outcome? {
        let candidates = ([local].compactMap { $0 } + remotes)
        guard let first = candidates.first else { return nil }
        precondition(candidates.allSatisfy { $0.id == first.id }, "Merging versions of different recipes")

        // Versions not dominated by any other version.
        var maxima: [RecipeVersion] = []
        for candidate in candidates {
            let dominated = candidates.contains { $0.vector.compare(candidate.vector) == .after }
            if !dominated, !maxima.contains(where: { $0.vector == candidate.vector }) {
                maxima.append(candidate)
            }
        }
        if maxima.count == 1 {
            return Outcome(head: maxima[0], conflictCopies: [])
        }

        let edits = maxima.filter { !$0.isDeleted }
        let pool = edits.isEmpty ? maxima : edits
        let winner = pool.max { lhs, rhs in
            lhs.modifiedAt != rhs.modifiedAt ? lhs.modifiedAt < rhs.modifiedAt : lhs.modifiedBy < rhs.modifiedBy
        }!
        let mergedVector = maxima.dropFirst().reduce(maxima[0].vector) { $0.merged(with: $1.vector) }
        let head = RecipeVersion(id: winner.id, content: winner.content, vector: mergedVector,
                                 modifiedAt: winner.modifiedAt, modifiedBy: winner.modifiedBy)

        var copies: [RecipeVersion] = []
        var seenContents: [RecipeContent] = winner.content.map { [$0] } ?? []
        for loser in pool where loser.vector != winner.vector {
            guard var content = loser.content, !seenContents.contains(content) else { continue }
            seenContents.append(content)
            content.title = RecipeConflictResolver.conflictCopyTitle(content.title)
            copies.append(RecipeVersion(
                id: StableUUID.make(from: "\(loser.id.uuidString)|\(stableKey(loser.vector))"),
                content: content,
                vector: loser.vector,
                modifiedAt: loser.modifiedAt,
                modifiedBy: loser.modifiedBy
            ))
        }
        return Outcome(head: head, conflictCopies: copies)
    }

    private static func stableKey(_ vector: VersionVector) -> String {
        vector.counters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
    }
}

/// Name-based UUID (FNV-1a, 128 bits). Deterministic on every platform, so two
/// devices derive the same id from the same input.
public enum StableUUID {
    public static func make(from string: String) -> UUID {
        var h1: UInt64 = 0xcbf29ce484222325
        var h2: UInt64 = 0x84222325cbf29ce4
        for byte in string.utf8 {
            h1 = (h1 ^ UInt64(byte)) &* 0x100000001b3
            h2 = (h2 ^ UInt64(byte)) &* 0x100000001b3
            h2 = (h2 << 7) | (h2 >> 57)
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8(truncatingIfNeeded: h1 >> (8 * UInt64(i)))
            bytes[8 + i] = UInt8(truncatingIfNeeded: h2 >> (8 * UInt64(i)))
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x50   // version 5 style
        bytes[8] = (bytes[8] & 0x3F) | 0x80   // RFC 4122 variant
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// Paths inside the shared library folder.
///
/// ```
/// <shared folder>/
///   NutiFit Library.json            marker (identifies the folder)
///   devices/<installation id>/<recipe id>.json
/// ```
/// Each iPhone writes only inside its own `devices/<id>` folder, so iCloud Drive
/// never has two devices writing the same file.
public enum LibraryFolderLayout {
    public static let markerFileName = "NutiFit Library.json"
    public static let devicesDirectory = "devices"

    public static func recipeFileName(for id: UUID) -> String { "\(id.uuidString).json" }

    /// Recipe id from a file name, including iCloud placeholders (".<name>.icloud").
    public static func recipeID(fromFileName name: String) -> (id: UUID, isPlaceholder: Bool)? {
        var base = name
        var placeholder = false
        if base.hasPrefix("."), base.hasSuffix(".icloud") {
            base = String(base.dropFirst().dropLast(".icloud".count))
            placeholder = true
        }
        guard base.hasSuffix(".json"), let id = UUID(uuidString: String(base.dropLast(5))) else { return nil }
        return (id, placeholder)
    }

    /// Device folder names are installation ids; anything else is ignored.
    public static func isDeviceDirectory(_ name: String) -> Bool {
        !name.hasPrefix(".") && !name.isEmpty
    }
}
