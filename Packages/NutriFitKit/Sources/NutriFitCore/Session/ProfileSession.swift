import Foundation
import Observation

/// Which profile is active on this iPhone.
///
/// The choice is a device setting (stored in `UserDefaults`), never part of the
/// synced or backed-up data: each iPhone remembers its own active profile.
/// Every screen that shows personal data reads `activeProfileID` and scopes its
/// queries with it.
@MainActor
@Observable
public final class ProfileSession {
    public private(set) var activeProfileID: UUID?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storageKey: String

    public init(defaults: UserDefaults = .standard, storageKey: String = "NutriFit.activeProfileID") {
        self.defaults = defaults
        self.storageKey = storageKey
        self.activeProfileID = defaults.string(forKey: storageKey).flatMap(UUID.init(uuidString:))
    }

    /// Makes `id` the active profile and remembers it across launches.
    public func activate(_ id: UUID) {
        activeProfileID = id
        defaults.set(id.uuidString, forKey: storageKey)
    }

    /// Forgets the active profile.
    public func clear() {
        activeProfileID = nil
        defaults.removeObject(forKey: storageKey)
    }

    /// Keeps the active profile consistent with the profiles that exist.
    ///
    /// If the active profile was deleted (or none is set) the first existing profile
    /// becomes active; with no profiles the selection is cleared.
    public func reconcile(withExisting profileIDs: [UUID]) {
        if let current = activeProfileID, profileIDs.contains(current) {
            return
        }
        if let first = profileIDs.first {
            activate(first)
        } else {
            clear()
        }
    }
}
