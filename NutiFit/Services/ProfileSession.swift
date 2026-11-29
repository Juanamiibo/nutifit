import Foundation
import Observation

/// Which profile is active on this iPhone. Stored locally (it is a device preference,
/// not personal data). Every profile-scoped view reads its id from here.
@MainActor
@Observable
final class ProfileSession {
    private static let key = "session.activeProfileID"
    private let defaults: UserDefaults

    private(set) var activeProfileID: UUID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.activeProfileID = defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:))
    }

    func activate(_ id: UUID?) {
        activeProfileID = id
        defaults.set(id?.uuidString, forKey: Self.key)
    }

    /// The active profile, falling back to the first one when the stored id no longer exists.
    func resolve(in profiles: [Profile]) -> Profile? {
        if let id = activeProfileID, let match = profiles.first(where: { $0.id == id }) { return match }
        return profiles.first
    }
}
