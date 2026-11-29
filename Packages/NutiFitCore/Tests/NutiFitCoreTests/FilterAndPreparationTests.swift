import XCTest
@testable import NutiFitCore

final class RecipeFilterTests: XCTestCase {

    private let light = RecipeSummary(perServing: Macros(energyKcal: 350, protein: 30, carbohydrates: 30, fat: 10), prepMinutes: 20, categories: [.meals], mealTypes: [.lunch, .dinner])
    private let breakfast = RecipeSummary(perServing: Macros(energyKcal: 450, protein: 15, carbohydrates: 60, fat: 15), prepMinutes: 10, categories: [.breakfasts], mealTypes: [.breakfast])
    private let unknown = RecipeSummary(perServing: nil, prepMinutes: nil, categories: [], mealTypes: [])

    func testNoFilterMatchesEverything() {
        let filter = RecipeFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertTrue([light, breakfast, unknown].allSatisfy(filter.matches))
    }

    func testFiltersCombine() {
        var filter = RecipeFilter()
        filter.calories = ValueRange(maximum: 400)
        filter.protein = ValueRange(minimum: 25)
        filter.mealTypes = [.dinner]
        filter.maxPrepMinutes = 30
        XCTAssertEqual(filter.activeCount, 4)
        XCTAssertTrue(filter.matches(light))
        XCTAssertFalse(filter.matches(breakfast))
        XCTAssertFalse(filter.matches(unknown), "Missing data never satisfies an active filter")
    }

    func testFatAndCarbRanges() {
        var filter = RecipeFilter()
        filter.fat = ValueRange(minimum: 12, maximum: 20)
        filter.carbohydrates = ValueRange(minimum: 50)
        XCTAssertTrue(filter.matches(breakfast))
        XCTAssertFalse(filter.matches(light))
    }

    func testDislikedFoods() {
        let found = PreferenceMatcher.dislikedFoods(["Mushrooms", "blue cheese", "cilantro"], in: ["200 g champiñones", "Button mushroom", "Cheddar cheese"])
        XCTAssertEqual(found, ["Mushrooms"])
    }

    func testImportedIngredientsAreOnlyLinkedWhenUnambiguous() {
        var content = RecipeContent(title: "T", ingredients: [
            IngredientLineParser.parse("2 tbsp olive oil"),
            IngredientLineParser.parse("200 g rice"),
            IngredientLineParser.parse("Salt to taste"),
            IngredientLineParser.parse("100 g zorblax")
        ], servings: 2)
        DraftPreparation.linkUnambiguousFoods(&content, catalog: .bundled)
        XCTAssertEqual(content.ingredients[0].food?.id, "olive-oil")
        XCTAssertNil(content.ingredients[1].food, "Rice is ambiguous (uncooked vs cooked)")
        XCTAssertEqual(content.ingredients[2].food?.id, "salt")
        XCTAssertTrue(content.ingredients[2].isExcluded)
        XCTAssertNil(content.ingredients[3].food)

        let nutrition = NutritionEngine.calculate(content)
        XCTAssertEqual(nutrition.status, .partial)
        XCTAssertEqual(Set(nutrition.ingredientsNeedingReview.map(\.name)), ["Rice", "Zorblax"])
    }
}
