import Foundation
import Testing
@testable import NutriFitCore

@Suite("Version vectors")
struct VersionVectorTests {
    @Test func comparisons() {
        let a = VersionVector(["juan": 2, "jorge": 1])
        #expect(a.compare(with: a) == .equal)
        #expect(a.compare(with: VersionVector(["juan": 1, "jorge": 1])) == .newer)
        #expect(a.compare(with: VersionVector(["juan": 2, "jorge": 3])) == .older)
        #expect(a.compare(with: VersionVector(["juan": 1, "jorge": 2])) == .concurrent)
        #expect(VersionVector().compare(with: VersionVector(["x": 1])) == .older)
    }

    @Test func incrementAndMerge() {
        let a = VersionVector(["juan": 1]).incremented(by: "juan").incremented(by: "jorge")
        #expect(a == VersionVector(["juan": 2, "jorge": 1]))
        #expect(VersionVector(["juan": 3, "jorge": 1]).merged(with: VersionVector(["jorge": 4])) == VersionVector(["juan": 3, "jorge": 4]))
    }
}

@Suite("Shared recipe files")
struct SharedRecipeFileTests {
    @Test func roundTripWithFoodAndImage() throws {
        let food = FoodCatalog.food(id: "usda:171077")!
        let recipe = SharedRecipe(
            id: UUID(), version: VersionVector(["a": 1]), modifiedAt: Date(timeIntervalSince1970: 1_800_000_000), modifiedBy: "a",
            title: "Pollo", meals: ["lunch", "dinner"], servings: 2, prepMethod: "stovetop",
            ingredients: [SharedIngredient(quantity: 300, unit: "g", name: "chicken breast", food: food)],
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 360, protein: 67.5, carbohydrates: 0, fat: 7.86), basis: .wholeRecipe),
            isFavorite: true, imageData: Data([0xFF, 0xD8])
        )
        #expect(try SharedRecipe.decoded(from: recipe.encoded()) == recipe)
    }

    @Test func fileNames() {
        let id = UUID()
        #expect(SharedRecipe.id(fromFileName: SharedRecipe.fileName(for: id)) == id)
        #expect(SharedRecipe.id(fromFileName: "notes.txt") == nil)
        #expect(SharedRecipe.id(fromFileName: "recipe-nonsense.json") == nil)
    }

    @Test func newerFormatIsRejected() throws {
        var recipe = SharedRecipe(id: UUID(), version: VersionVector(), modifiedAt: Date(), modifiedBy: "a")
        recipe.format = SharedRecipe.formatVersion + 1
        let data = try recipe.encoded()
        #expect(throws: NutriFitError.self) { try SharedRecipe.decoded(from: data) }
    }
}

@Suite("Sync planner")
struct SyncPlannerTests {
    private let id = UUID()
    private let v1 = VersionVector(["juan": 1])
    private let v2 = VersionVector(["juan": 1, "jorge": 1])

    private func remote(_ version: VersionVector, deleted: Bool = false) -> SharedRecipe {
        SharedRecipe(id: id, version: version, modifiedAt: Date(), modifiedBy: "jorge", deleted: deleted, title: "Stew")
    }

    @Test func newLocalRecipeIsExported() {
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: nil, changed: true)], remote: []) == [.export(id)])
    }

    @Test func newRemoteRecipeIsImported() {
        #expect(SyncPlanner.plan(local: [], remote: [remote(v1)]) == [.importRemote(id)])
        #expect(SyncPlanner.plan(local: [], remote: [remote(v1, deleted: true)]).isEmpty, "Tombstones are not imported")
    }

    @Test func nothingChanged() {
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: false)], remote: [remote(v1)]).isEmpty)
    }

    @Test func onlyLocalChange() {
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: true)], remote: [remote(v1)]) == [.export(id)])
    }

    @Test func onlyRemoteChange() {
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: false)], remote: [remote(v2)]) == [.applyRemote(id)])
    }

    @Test func bothChangedIsAConflictNeverAnOverwrite() {
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: true)], remote: [remote(v2)]) == [.conflict(id)])
    }

    @Test func deletions() {
        // Deleted on the other iPhone, unchanged here: delete here.
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: false)], remote: [remote(v2, deleted: true)]) == [.deleteLocal(id)])
        // Deleted there, edited here: the edit wins.
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: true)], remote: [remote(v2, deleted: true)]) == [.keepEditedDeletedElsewhere(id)])
        // Deleted here, unchanged there: write the tombstone.
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: true, deleted: true)], remote: [remote(v1)]) == [.exportDeletion(id)])
        // Deleted here, edited there: their edit wins and comes back.
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: v1, changed: true, deleted: true)], remote: [remote(v2)]) == [.applyRemote(id)])
        // Deleted here before ever being shared: nothing to write.
        #expect(SyncPlanner.plan(local: [LocalSyncState(id: id, base: nil, changed: true, deleted: true)], remote: []).isEmpty)
    }
}
