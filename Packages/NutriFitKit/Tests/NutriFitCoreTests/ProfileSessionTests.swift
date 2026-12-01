import Foundation
import Testing
@testable import NutriFitCore

@MainActor
@Suite("ProfileSession", .serialized)
struct ProfileSessionTests {
    /// A throwaway defaults domain per test so tests never touch real settings.
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "NutriFitTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test func startsWithoutActiveProfile() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ProfileSession(defaults: defaults).activeProfileID == nil)
    }

    @Test func activeProfileSurvivesRelaunch() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        ProfileSession(defaults: defaults).activate(id)
        // A new session object simulates the next app launch.
        #expect(ProfileSession(defaults: defaults).activeProfileID == id)
    }

    @Test func reconcileKeepsExistingActiveProfile() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UUID(), second = UUID()
        let session = ProfileSession(defaults: defaults)
        session.activate(second)
        session.reconcile(withExisting: [first, second])
        #expect(session.activeProfileID == second)
    }

    @Test func reconcileFallsBackWhenActiveProfileWasDeleted() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let remaining = UUID()
        let session = ProfileSession(defaults: defaults)
        session.activate(UUID())
        session.reconcile(withExisting: [remaining])
        #expect(session.activeProfileID == remaining)
        #expect(ProfileSession(defaults: defaults).activeProfileID == remaining)
    }

    @Test func reconcileClearsWhenNoProfilesExist() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = ProfileSession(defaults: defaults)
        session.activate(UUID())
        session.reconcile(withExisting: [])
        #expect(session.activeProfileID == nil)
        #expect(ProfileSession(defaults: defaults).activeProfileID == nil)
    }

    @Test func reconcileActivatesFirstProfileWhenNoneSelected() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UUID(), second = UUID()
        let session = ProfileSession(defaults: defaults)
        session.reconcile(withExisting: [first, second])
        #expect(session.activeProfileID == first)
    }

    @Test func corruptStoredValueIsIgnored() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("not-a-uuid", forKey: "NutriFit.activeProfileID")
        #expect(ProfileSession(defaults: defaults).activeProfileID == nil)
    }
}
