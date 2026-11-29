import Foundation

/// Decides what one sync pass must do, given what this iPhone has and what the
/// shared folder contains. Pure and deterministic; the app only performs the I/O.
public enum LibrarySyncPlanner {

    public struct Plan: Hashable, Sendable {
        /// Versions to store on this iPhone (insert, update, or delete when `isDeleted`).
        public var applyLocally: [RecipeVersion]
        /// Versions to write into this iPhone's own folder.
        public var writeToOwnFolder: [RecipeVersion]
        /// Number of conflicts resolved in this pass (for the status screen).
        public var conflictsResolved: Int

        public var isEmpty: Bool { applyLocally.isEmpty && writeToOwnFolder.isEmpty }
    }

    /// - Parameters:
    ///   - local: this iPhone's current version of each recipe (deleted ones as tombstones).
    ///   - folder: versions found in the shared folder, by device folder name.
    public static func plan(local: [UUID: RecipeVersion], folder: [String: [UUID: RecipeVersion]]) -> Plan {
        var remoteByID: [UUID: [RecipeVersion]] = [:]
        for versions in folder.values {
            for (id, version) in versions { remoteByID[id, default: []].append(version) }
        }
        func inFolder(_ version: RecipeVersion) -> Bool {
            remoteByID[version.id]?.contains(version) ?? false
        }

        var apply: [UUID: RecipeVersion] = [:]
        var write: [UUID: RecipeVersion] = [:]
        var conflicts = 0

        let ids = Set(local.keys).union(remoteByID.keys)
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let outcome = LibraryMerge.merge(local: local[id], remotes: remoteByID[id] ?? []) else { continue }
            if local[id] != outcome.head { apply[id] = outcome.head }
            if !inFolder(outcome.head) { write[id] = outcome.head }
            if !outcome.conflictCopies.isEmpty { conflicts += 1 }
            for copy in outcome.conflictCopies {
                if local[copy.id] == nil { apply[copy.id] = apply[copy.id] ?? copy }
                if !inFolder(copy) && local[copy.id] == nil { write[copy.id] = write[copy.id] ?? copy }
            }
        }
        func sorted(_ values: Dictionary<UUID, RecipeVersion>.Values) -> [RecipeVersion] {
            values.sorted { $0.id.uuidString < $1.id.uuidString }
        }
        return Plan(applyLocally: sorted(apply.values), writeToOwnFolder: sorted(write.values), conflictsResolved: conflicts)
    }
}
