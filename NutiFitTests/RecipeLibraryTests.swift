import XCTest
import SwiftData
import CloudKit
@testable import NutiFit

@MainActor
final class RecipeRepositoryTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var sync: LocalOnlyLibrarySync!
    private var repository: RecipeRepository!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeInMemory()
        context = container.mainContext
        sync = LocalOnlyLibrarySync()
        repository = RecipeRepository(context: context, sync: sync)
    }

    private func pancakes() -> RecipeContent {
        RecipeContent(
            title: "Banana Pancakes",
            ingredients: [
                RecipeIngredient(name: "Banana", quantity: 2, unit: .piece, food: FoodCatalog.bundled.food(withID: "banana")),
                RecipeIngredient(name: "Eggs", quantity: 2, unit: .piece, food: FoodCatalog.bundled.food(withID: "egg-whole-raw"))
            ],
            steps: ["Mash", "Cook"],
            servings: 2,
            categories: [.breakfasts],
            mealTypes: [.breakfast]
        )
    }

    func testCreateAssignsZoneQueuesSyncAndCachesNutrition() throws {
        let recipe = try repository.create(pancakes())
        XCTAssertEqual(sync.saved, [recipe.id])
        XCTAssertTrue(recipe.needsUpload)
        XCTAssertEqual(recipe.zoneName, LibraryLocation.defaultZoneName)
        XCTAssertEqual(recipe.zoneOwnerName, LibraryLocation.currentUserOwnerName)
        // 2 × 118 g banana (89 kcal/100 g) + 2 × 50 g egg (143 kcal/100 g), over 2 servings.
        XCTAssertEqual(recipe.kcalPerServing ?? 0, (2 * 118 * 0.89 + 2 * 50 * 1.43) / 2, accuracy: 1e-9)
        XCTAssertEqual(recipe.status, .estimated, "Piece weights are typical, so the result is estimated")
        XCTAssertTrue(recipe.categories.contains(.breakfasts))
    }

    func testInvalidRecipeIsRejected() {
        XCTAssertThrowsError(try repository.create(RecipeContent(title: "", servings: 2)))
        XCTAssertThrowsError(try repository.create(RecipeContent(title: "No servings", servings: nil)))
        XCTAssertTrue(sync.saved.isEmpty)
    }

    func testManualValuesSurviveSavingAndReopening() throws {
        var content = pancakes()
        let manual = Macros(energyKcal: 250, protein: 12, carbohydrates: 30, fat: 8)
        content.nutritionMode = .manual(perServing: manual, source: .userEntered)
        let recipe = try repository.create(content)

        var edited = recipe.content
        edited.ingredients[0].quantity = 5
        try repository.update(recipe, with: edited)

        let reopened = try XCTUnwrap(repository.recipe(id: recipe.id))
        XCTAssertEqual(NutritionEngine.effective(reopened.content).perServing, manual)
        XCTAssertTrue(reopened.isManualNutrition)
        XCTAssertEqual(reopened.kcalPerServing, 250)
    }

    func testEditingQuantitiesRecalculates() throws {
        let recipe = try repository.create(pancakes())
        let before = try XCTUnwrap(recipe.kcalPerServing)
        var edited = recipe.content
        edited.servings = 4
        try repository.update(recipe, with: edited)
        XCTAssertEqual(recipe.kcalPerServing ?? 0, before / 2, accuracy: 1e-9)
        XCTAssertEqual(sync.saved.count, 2)
    }

    func testDeleteRemovesFavoritesAndQueuesRemoteDelete() throws {
        let recipe = try repository.create(pancakes())
        let profileID = UUID()
        try repository.toggleFavorite(recipe.id, profileID: profileID)
        let id = recipe.id
        try repository.delete(recipe)
        XCTAssertEqual(sync.deleted, [id])
        XCTAssertNil(repository.recipe(id: id))
        XCTAssertTrue(try context.fetch(FetchDescriptor<FavoriteRecipe>()).isEmpty)
    }

    func testDuplicateCandidatesAreReportedNotMerged() throws {
        try repository.create(pancakes())
        var similar = pancakes()
        similar.title = "Easy banana pancakes"
        let candidates = repository.duplicateCandidates(for: similar)
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(try repository.allRecipes().count, 1, "Detection must not change the library")
    }
}

/// The part of iCloud sync that can run without an iCloud account: CKRecord mapping.
/// Device-to-device scenarios are manual tests (docs/TESTING.md) because they need
/// two Apple IDs and a configured CloudKit container.
final class RecipeRecordMappingTests: XCTestCase {

    func testSystemFieldsRoundTrip() throws {
        let zone = CKRecordZone.ID(zoneName: LibraryLocation.defaultZoneName, ownerName: CKCurrentUserDefaultName)
        let record = CKRecord(recordType: LibrarySyncEngine.recordType, recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))
        let data = LibrarySyncEngine.encodeSystemFields(record)
        let restored = try XCTUnwrap(LibrarySyncEngine.decodeSystemFields(data))
        XCTAssertEqual(restored.recordID, record.recordID)
        XCTAssertEqual(restored.recordType, record.recordType)
    }

    func testPayloadIsReadFromEncryptedField() throws {
        let content = RecipeContent(title: "Synced", ingredients: [RecipeIngredient(name: "Oats", quantity: 40, unit: .gram, food: FoodCatalog.bundled.food(withID: "oats-rolled"))], servings: 1)
        let payload = RecipeSyncPayload(content: content, modifiedAt: Date(timeIntervalSinceReferenceDate: 1000), modifiedBy: "device-A")
        let record = CKRecord(recordType: LibrarySyncEngine.recordType, recordID: CKRecord.ID(recordName: UUID().uuidString))
        record.encryptedValues["payload"] = try payload.encoded()
        XCTAssertEqual(LibrarySyncEngine.payload(from: record), payload)

        let other = CKRecord(recordType: "SomethingElse")
        other.encryptedValues["payload"] = try payload.encoded()
        XCTAssertNil(LibrarySyncEngine.payload(from: other), "Only Recipe records are read")
    }

    func testLocationMapping() {
        let own = LibraryLocation.own
        XCTAssertEqual(own.zoneID.ownerName, CKCurrentUserDefaultName)
        XCTAssertEqual(LibraryLocation.currentUserOwnerName, CKCurrentUserDefaultName, "Persistence must use CloudKit's constant value")
        let shared = LibraryLocation(zoneID: CKRecordZone.ID(zoneName: "RecipeLibrary", ownerName: "_abc123"))
        XCTAssertFalse(shared.isOwn)
        XCTAssertEqual(shared.zoneID.ownerName, "_abc123")
    }
}
