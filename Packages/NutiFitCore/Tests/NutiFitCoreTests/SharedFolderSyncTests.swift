import XCTest
@testable import NutiFitCore

/// Requirement 13.2 — the logic of the shared-folder library, simulated with two iPhones.
/// Each simulated iPhone has a local store and writes only its own folder; the
/// "iCloud Drive folder" is a dictionary visible to both.
final class SharedFolderSyncTests: XCTestCase {

    /// Minimal model of one iPhone running NutiFit.
    private struct Phone {
        let device: String
        var local: [UUID: RecipeVersion] = [:]

        mutating func save(_ id: UUID, title: String, at time: TimeInterval) {
            local[id] = RecipeVersion.edit(of: local[id], id: id, content: RecipeContent(title: title, servings: 2),
                                           at: Date(timeIntervalSince1970: time), device: device)
        }

        mutating func delete(_ id: UUID, at time: TimeInterval) {
            local[id] = RecipeVersion.edit(of: local[id], id: id, content: nil, at: Date(timeIntervalSince1970: time), device: device)
        }

        /// One sync pass against the shared folder. Returns the plan.
        @discardableResult
        mutating func sync(_ folder: inout [String: [UUID: RecipeVersion]]) -> LibrarySyncPlanner.Plan {
            let plan = LibrarySyncPlanner.plan(local: local, folder: folder)
            for version in plan.applyLocally { local[version.id] = version }
            for version in plan.writeToOwnFolder { folder[device, default: [:]][version.id] = version }
            return plan
        }

        func title(_ id: UUID) -> String? { local[id]?.content?.title }
        var visibleTitles: Set<String> { Set(local.values.compactMap { $0.content?.title }) }
    }

    private var folder: [String: [UUID: RecipeVersion]] = [:]
    private var son = Phone(device: "son-iphone")
    private var dad = Phone(device: "dad-iphone")
    private let soup = UUID()

    private func syncUntilStable(file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 {
            let a = son.sync(&folder)
            let b = dad.sync(&folder)
            if a.isEmpty && b.isEmpty { return }
        }
        XCTFail("The two iPhones did not converge", file: file, line: line)
    }

    func testRecipeAddedOnOneIPhoneAppearsOnTheOther() {
        son.save(soup, title: "Lentil soup", at: 100)
        let plan = son.sync(&folder)
        XCTAssertEqual(plan.writeToOwnFolder.map(\.id), [soup])
        dad.sync(&folder)
        XCTAssertEqual(dad.title(soup), "Lentil soup")
        XCTAssertNil(folder["dad-iphone"]?[soup], "No need to duplicate a version already in the folder")
    }

    func testRecipeAddedFromTheSecondIPhone() {
        dad.save(soup, title: "Dad's stew", at: 100)
        syncUntilStable()
        XCTAssertEqual(son.title(soup), "Dad's stew")
    }

    func testSequentialEditsAreNotConflicts() {
        son.save(soup, title: "Soup v1", at: 100)
        syncUntilStable()
        dad.save(soup, title: "Soup v2", at: 200)   // dad edits on top of v1
        syncUntilStable()
        son.save(soup, title: "Soup v3", at: 150)   // son edits on top of v2, even with an earlier clock
        syncUntilStable()
        XCTAssertEqual(son.title(soup), "Soup v3")
        XCTAssertEqual(dad.title(soup), "Soup v3", "Causality, not clocks, decides")
        XCTAssertEqual(son.visibleTitles.count, 1, "No conflict copy for sequential edits")
    }

    func testConcurrentEditsKeepBothVersionsAndConverge() {
        son.save(soup, title: "Soup", at: 100)
        syncUntilStable()
        // Both edit while offline.
        son.save(soup, title: "Soup with chorizo", at: 300)
        dad.save(soup, title: "Soup without salt", at: 200)
        syncUntilStable()

        XCTAssertEqual(son.title(soup), "Soup with chorizo", "The most recent edit wins")
        XCTAssertEqual(dad.title(soup), "Soup with chorizo")
        let expected: Set<String> = ["Soup with chorizo", "Soup without salt (conflicted copy)"]
        XCTAssertEqual(son.visibleTitles, expected)
        XCTAssertEqual(dad.visibleTitles, expected, "Both iPhones create the same single copy")
        XCTAssertEqual(son.local, dad.local, "Both iPhones end in exactly the same state")
    }

    func testDeletionPropagates() {
        son.save(soup, title: "Soup", at: 100)
        syncUntilStable()
        dad.delete(soup, at: 200)
        syncUntilStable()
        XCTAssertTrue(son.local[soup]?.isDeleted ?? false)
        XCTAssertTrue(son.visibleTitles.isEmpty)
    }

    func testEditWinsOverConcurrentDeletion() {
        son.save(soup, title: "Soup", at: 100)
        syncUntilStable()
        dad.delete(soup, at: 300)
        son.save(soup, title: "Soup, improved", at: 200)
        syncUntilStable()
        XCTAssertEqual(dad.title(soup), "Soup, improved", "No work is lost when one deletes while the other edits")
        XCTAssertEqual(son.title(soup), "Soup, improved")
    }

    func testReinstalledIPhoneRecoversTheLibrary() {
        son.save(soup, title: "Soup", at: 100)
        dad.save(UUID(), title: "Stew", at: 110)
        syncUntilStable()
        var reinstalled = Phone(device: "son-iphone-new-install")
        reinstalled.sync(&folder)
        XCTAssertEqual(reinstalled.visibleTitles, ["Soup", "Stew"])
    }

    func testOfflineEditsAreSentLater() {
        son.save(soup, title: "Soup", at: 100)
        // No sync for a while (offline); more edits accumulate locally.
        son.save(soup, title: "Soup v2", at: 200)
        son.save(UUID(), title: "Salad", at: 210)
        XCTAssertTrue(folder.isEmpty)
        syncUntilStable()
        XCTAssertEqual(dad.visibleTitles, ["Soup v2", "Salad"])
    }

    func testVersionVectorOrdering() {
        let a = VersionVector(["A": 1])
        let ab = a.incremented(for: "B")
        XCTAssertEqual(a.compare(ab), .before)
        XCTAssertEqual(ab.compare(a), .after)
        XCTAssertEqual(ab.compare(ab), .equal)
        XCTAssertEqual(a.incremented(for: "A").compare(ab), .concurrent)
        XCTAssertEqual(VersionVector(["A": 2]).merged(with: VersionVector(["A": 1, "B": 3])), VersionVector(["A": 2, "B": 3]))
    }

    func testStableUUIDIsDeterministic() {
        XCTAssertEqual(StableUUID.make(from: "x"), StableUUID.make(from: "x"))
        XCTAssertNotEqual(StableUUID.make(from: "x"), StableUUID.make(from: "y"))
    }

    func testFileNamesAndICloudPlaceholders() {
        let id = UUID()
        XCTAssertEqual(LibraryFolderLayout.recipeID(fromFileName: "\(id.uuidString).json")?.id, id)
        let placeholder = LibraryFolderLayout.recipeID(fromFileName: ".\(id.uuidString).json.icloud")
        XCTAssertEqual(placeholder?.id, id)
        XCTAssertEqual(placeholder?.isPlaceholder, true)
        XCTAssertNil(LibraryFolderLayout.recipeID(fromFileName: "notes.txt"))
    }

    func testFileRoundTripAndFutureFormatRejection() throws {
        let version = RecipeVersion.edit(of: nil, id: soup, content: RecipeContent(title: "Soup", servings: 2), at: Date(), device: "A")
        let file = LibraryRecipeFile(recipe: version)
        XCTAssertEqual(try LibraryRecipeFile.decode(file.encoded()), file)
        var future = file
        future.format = 99
        XCTAssertThrowsError(try LibraryRecipeFile.decode(future.encoded()))
    }
}
