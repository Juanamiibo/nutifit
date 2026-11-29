import XCTest
import SwiftData
@testable import NutiFit

@MainActor
final class RecipeRepositoryTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var sync: LocalOnlyLibrarySync!
    private var repository: RecipeRepository!

    override func setUp() async throws {
        container = try ModelContainerFactory.makeTemporary()
        context = container.mainContext
        sync = LocalOnlyLibrarySync()
        repository = RecipeRepository(context: context, sync: sync, deviceID: "test-device")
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

    func testCreateVersionsTheRecipeAndCachesNutrition() throws {
        let recipe = try repository.create(pancakes())
        XCTAssertEqual(sync.changeCount, 1)
        XCTAssertEqual(recipe.vector, VersionVector(["test-device": 1]))
        // 2 × 118 g banana (89 kcal/100 g) + 2 × 50 g egg (143 kcal/100 g), over 2 servings.
        let bananaKcal: Double = 2 * 118 * 0.89
        let eggKcal: Double = 2 * 50 * 1.43
        let expectedPerServing: Double = (bananaKcal + eggKcal) / 2
        XCTAssertEqual(recipe.kcalPerServing ?? 0, expectedPerServing, accuracy: 1e-9)
        XCTAssertEqual(recipe.status, .estimated, "Piece weights are typical, so the result is estimated")
        XCTAssertTrue(recipe.categories.contains(.breakfasts))
    }

    func testEveryEditIncrementsTheVersion() throws {
        let recipe = try repository.create(pancakes())
        var edited = recipe.content
        edited.servings = 4
        try repository.update(recipe, with: edited)
        XCTAssertEqual(recipe.vector, VersionVector(["test-device": 2]))
        XCTAssertEqual(sync.changeCount, 2)
    }

    func testInvalidRecipeIsRejected() {
        XCTAssertThrowsError(try repository.create(RecipeContent(title: "", servings: 2)))
        XCTAssertThrowsError(try repository.create(RecipeContent(title: "No servings", servings: nil)))
        XCTAssertEqual(sync.changeCount, 0)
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
    }

    func testDeleteLeavesTombstoneAndRemovesFavorites() throws {
        let recipe = try repository.create(pancakes())
        try repository.toggleFavorite(recipe.id, profileID: UUID())
        let id = recipe.id
        try repository.delete(recipe)
        XCTAssertNil(repository.recipe(id: id))
        XCTAssertTrue(try context.fetch(FetchDescriptor<FavoriteRecipe>()).isEmpty)
        let tombstone = try XCTUnwrap(try context.fetch(FetchDescriptor<RecipeTombstone>()).first?.version)
        XCTAssertEqual(tombstone.id, id)
        XCTAssertTrue(tombstone.isDeleted)
        XCTAssertEqual(tombstone.vector, VersionVector(["test-device": 2]))
    }

    func testDuplicateCandidatesAreReportedNotMerged() throws {
        try repository.create(pancakes())
        var similar = pancakes()
        similar.title = "Easy banana pancakes"
        XCTAssertEqual(repository.duplicateCandidates(for: similar).count, 1)
        XCTAssertEqual(try repository.allRecipes().count, 1, "Detection must not change the library")
    }
}
