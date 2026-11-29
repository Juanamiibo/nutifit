import Foundation

/// What is stored in a CloudKit record for a recipe.
public struct RecipeSyncPayload: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var content: RecipeContent
    /// Time of the last user edit, set on the device that made it.
    public var modifiedAt: Date
    /// Anonymous per-install identifier of the device that made the edit.
    public var modifiedBy: String

    public init(content: RecipeContent, modifiedAt: Date, modifiedBy: String) {
        self.content = content
        self.modifiedAt = modifiedAt
        self.modifiedBy = modifiedBy
    }

    public func encoded() throws -> Data {
        try CoreJSON.encode(self)
    }

    public static func decode(_ data: Data) throws -> RecipeSyncPayload {
        try CoreJSON.decode(RecipeSyncPayload.self, from: data)
    }
}

/// Resolves a conflict between an unsent local edit and a newer server version
/// of the same recipe (both iPhones edited it while one was offline).
///
/// Policy — deterministic, and nothing is lost:
/// * Identical content → no conflict.
/// * Otherwise the most recent edit (`modifiedAt`) wins, ties broken by device id
///   so both phones reach the same answer.
/// * The losing version is returned as `preservedCopy`; the app saves it as a
///   separate recipe titled "… (conflicted copy)" so the user can compare and delete it.
public enum RecipeConflictResolver {

    public struct Resolution: Hashable, Sendable {
        public var winner: RecipeSyncPayload
        public var localWins: Bool
        public var preservedCopy: RecipeContent?
    }

    public static func resolve(local: RecipeSyncPayload, server: RecipeSyncPayload) -> Resolution {
        if local.content == server.content {
            return Resolution(winner: server, localWins: false, preservedCopy: nil)
        }
        let localWins: Bool
        if local.modifiedAt != server.modifiedAt {
            localWins = local.modifiedAt > server.modifiedAt
        } else {
            localWins = local.modifiedBy > server.modifiedBy
        }
        let loser = localWins ? server.content : local.content
        var copy = loser
        copy.title = conflictCopyTitle(loser.title)
        return Resolution(winner: localWins ? local : server, localWins: localWins, preservedCopy: copy)
    }

    public static func conflictCopyTitle(_ title: String) -> String {
        let suffix = " (conflicted copy)"
        return title.hasSuffix(suffix) ? title : title + suffix
    }
}
