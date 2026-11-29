import XCTest
@testable import NutiFitCore

/// Section 13.1 of the requirements: nutrition calculation.
final class NutritionEngineTests: XCTestCase {

    // A food with round numbers so expected values are obvious.
    private let testFood = FoodItem(
        id: "test-food",
        name: "Test food",
        state: .raw,
        basis: .per100g,
        per100: Macros(energyKcal: 200, protein: 20, carbohydrates: 10, fat: 5),
        source: NutritionSource(kind: .localCatalog, reference: "test-food")
    )

    private func ingredient(_ food: FoodItem?, _ quantity: Double?, _ unit: MeasurementUnit?, name: String = "Item") -> RecipeIngredient {
        RecipeIngredient(name: name, quantity: quantity, unit: unit, food: food)
    }

    // MARK: Per 100 g and arbitrary amounts

    func testPer100GramsReturnsCatalogValues() {
        let result = NutritionEngine.evaluate(food: testFood, quantity: 100, unit: .gram)
        XCTAssertEqual(result.macros, Macros(energyKcal: 200, protein: 20, carbohydrates: 10, fat: 5))
        XCTAssertEqual(result.status, .complete)
    }

    func testRequirementExampleProtein150g() {
        // "20 g protein per 100 g, 150 g used → 30 g protein."
        let result = NutritionEngine.evaluate(food: testFood, quantity: 150, unit: .gram)
        XCTAssertEqual(result.macros?.protein ?? 0, 30, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.energyKcal ?? 0, 300, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.carbohydrates ?? 0, 15, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.fat ?? 0, 7.5, accuracy: 1e-9)
    }

    func testKilogramsAndOuncesAreExactMassConversions() {
        let kg = NutritionEngine.evaluate(food: testFood, quantity: 0.25, unit: .kilogram)
        XCTAssertEqual(kg.macros?.energyKcal ?? 0, 500, accuracy: 1e-9)
        XCTAssertEqual(kg.status, .complete)

        let oz = NutritionEngine.evaluate(food: testFood, quantity: 1, unit: .ounce)
        XCTAssertEqual(oz.basisAmount ?? 0, 28.349523125, accuracy: 1e-9)
        XCTAssertEqual(oz.status, .complete)
    }

    func testRealCatalogChickenBreast150g() throws {
        let chicken = try XCTUnwrap(FoodCatalog.bundled.food(withID: "chicken-breast-raw"))
        let result = NutritionEngine.evaluate(food: chicken, quantity: 150, unit: .gram)
        // 120 kcal, 22.5 g protein, 2.6 g fat per 100 g.
        XCTAssertEqual(result.macros?.energyKcal ?? 0, 180, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.protein ?? 0, 33.75, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.fat ?? 0, 3.9, accuracy: 1e-9)
        XCTAssertEqual(result.source?.kind, .localCatalog)
    }

    // MARK: Recipes and servings

    func testRecipeTotalsAndPerServing() {
        // Requirement example: 800 kcal, 4 servings → 200 kcal per serving.
        let food = FoodItem(id: "f", name: "F", per100: Macros(energyKcal: 400, protein: 10, carbohydrates: 50, fat: 20), source: .userEntered)
        let recipe = RecipeContent(title: "R", ingredients: [ingredient(food, 200, .gram)], servings: 4)
        let nutrition = NutritionEngine.calculate(recipe)
        XCTAssertEqual(nutrition.total.energyKcal, 800, accuracy: 1e-9)
        XCTAssertEqual(nutrition.perServing?.energyKcal ?? 0, 200, accuracy: 1e-9)
        XCTAssertEqual(nutrition.perServing?.protein ?? 0, 5, accuracy: 1e-9)
        XCTAssertEqual(nutrition.status, .complete)
    }

    func testChangingServingsRecalculatesPerServingOnly() {
        var recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, 300, .gram)], servings: 2)
        let two = NutritionEngine.calculate(recipe)
        recipe.servings = 3
        let three = NutritionEngine.calculate(recipe)
        XCTAssertEqual(two.total, three.total, "Total must not depend on servings")
        XCTAssertEqual(two.perServing?.energyKcal ?? 0, 300, accuracy: 1e-9)
        XCTAssertEqual(three.perServing?.energyKcal ?? 0, 200, accuracy: 1e-9)
    }

    func testChangingQuantityRecalculates() {
        var recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, 100, .gram)], servings: 1)
        XCTAssertEqual(NutritionEngine.calculate(recipe).total.energyKcal, 200, accuracy: 1e-9)
        recipe.ingredients[0].quantity = 250
        XCTAssertEqual(NutritionEngine.calculate(recipe).total.energyKcal, 500, accuracy: 1e-9)
    }

    func testMissingServingsGivesNoPerServingValue() {
        let recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, 100, .gram)], servings: nil)
        let nutrition = NutritionEngine.calculate(recipe)
        XCTAssertNil(nutrition.perServing)
        XCTAssertEqual(nutrition.total.energyKcal, 200, accuracy: 1e-9)
    }

    // MARK: Unknown and incomplete ingredients

    func testUnknownIngredientMakesRecipePartialAndIsListed() {
        let recipe = RecipeContent(
            title: "R",
            ingredients: [
                ingredient(testFood, 100, .gram, name: "Known"),
                ingredient(nil, 50, .gram, name: "Mystery spice paste")
            ],
            servings: 2
        )
        let nutrition = NutritionEngine.calculate(recipe)
        XCTAssertEqual(nutrition.status, .partial)
        XCTAssertEqual(nutrition.ingredientsNeedingReview.map(\.name), ["Mystery spice paste"])
        XCTAssertEqual(nutrition.ingredientsNeedingReview.first?.issue, .noNutritionData)
        // The known part is still summed, but flagged as partial (a lower bound).
        XCTAssertEqual(nutrition.total.energyKcal, 200, accuracy: 1e-9)
    }

    func testMissingQuantityIsPartialNotZero() {
        let recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, nil, nil, name: "Oil")], servings: 1)
        let nutrition = NutritionEngine.calculate(recipe)
        XCTAssertEqual(nutrition.status, .partial)
        XCTAssertEqual(nutrition.evaluations.first?.issue, .missingQuantity)
        XCTAssertNil(nutrition.evaluations.first?.macros)
    }

    func testManualIngredientValuesCountAsComplete() {
        var line = ingredient(nil, 1, .piece, name: "Homemade sauce")
        line.manualMacros = Macros(energyKcal: 90, protein: 1, carbohydrates: 4, fat: 8)
        let recipe = RecipeContent(title: "R", ingredients: [line], servings: 1)
        let nutrition = NutritionEngine.calculate(recipe)
        XCTAssertEqual(nutrition.status, .complete)
        XCTAssertEqual(nutrition.total.energyKcal, 90, accuracy: 1e-9)
        XCTAssertEqual(nutrition.evaluations.first?.source?.kind, .userEntered)
    }

    func testExcludedIngredientDoesNotMakeRecipePartial() {
        var salt = ingredient(nil, nil, nil, name: "Salt")
        salt.isExcluded = true
        let recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, 100, .gram), salt], servings: 1)
        XCTAssertEqual(NutritionEngine.calculate(recipe).status, .complete)
    }

    func testEmptyRecipeIsPartial() {
        let nutrition = NutritionEngine.calculate(RecipeContent(title: "Empty", servings: 1))
        XCTAssertEqual(nutrition.status, .partial)
        XCTAssertEqual(nutrition.recipeIssues, [.noIngredients])
    }

    func testStatusCombinationOrder() {
        XCTAssertEqual(NutritionStatus.combined([.complete, .estimated]), .estimated)
        XCTAssertEqual(NutritionStatus.combined([.estimated, .partial, .complete]), .partial)
        XCTAssertEqual(NutritionStatus.combined([]), .complete)
    }

    // MARK: Raw vs cooked

    func testRawAndCookedRiceAreDistinctAndNotMixed() throws {
        let catalog = FoodCatalog.bundled
        let raw = try XCTUnwrap(catalog.food(withID: "rice-white-uncooked"))
        let cooked = try XCTUnwrap(catalog.food(withID: "rice-white-cooked"))
        XCTAssertEqual(raw.state, .uncooked)
        XCTAssertEqual(cooked.state, .cooked)
        let rawResult = NutritionEngine.evaluate(food: raw, quantity: 100, unit: .gram)
        let cookedResult = NutritionEngine.evaluate(food: cooked, quantity: 100, unit: .gram)
        XCTAssertEqual(rawResult.macros?.energyKcal ?? 0, 365, accuracy: 1e-9)
        XCTAssertEqual(cookedResult.macros?.energyKcal ?? 0, 130, accuracy: 1e-9)
    }

    func testRawAndCookedChickenAreDistinct() throws {
        let catalog = FoodCatalog.bundled
        let raw = try XCTUnwrap(catalog.food(withID: "chicken-breast-raw"))
        let cooked = try XCTUnwrap(catalog.food(withID: "chicken-breast-cooked"))
        XCTAssertNotEqual(raw.per100, cooked.per100)
        XCTAssertEqual(raw.state, .raw)
        XCTAssertEqual(cooked.state, .cooked)
    }

    // MARK: Rounding

    func testRoundingHalfAwayFromZero() {
        XCTAssertEqual(NutritionRounding.grams(2.45), 2.5)
        XCTAssertEqual(NutritionRounding.grams(2.44), 2.4)
        XCTAssertEqual(NutritionRounding.grams(0.05), 0.1)
        XCTAssertEqual(NutritionRounding.kcal(199.5), 200)
        XCTAssertEqual(NutritionRounding.kcal(199.49), 199)
        XCTAssertEqual(NutritionRounding.round(1.005, decimals: 2), 1.01)
    }

    func testRoundingHappensAfterSumming() {
        // 3 × 0.04 g = 0.12 g → 0.1 g. Rounding each first would give 0.0 g.
        let food = FoodItem(id: "f", name: "F", per100: Macros(energyKcal: 0, protein: 0.04, carbohydrates: 0, fat: 0), source: .userEntered)
        let recipe = RecipeContent(title: "R", ingredients: (0..<3).map { _ in ingredient(food, 100, .gram) }, servings: 1)
        let total = NutritionEngine.calculate(recipe).total
        XCTAssertEqual(total.rounded().protein, 0.1)
    }

    // MARK: Unit conversions

    func testVolumeOnlyFoodWithoutDensityCannotBeWeighed() {
        // A per-100 g food with no density: "200 ml" must NOT be treated as 200 g.
        let result = NutritionEngine.evaluate(food: testFood, quantity: 200, unit: .milliliter)
        XCTAssertNil(result.macros)
        XCTAssertEqual(result.issue, .needsDensity)
        XCTAssertEqual(result.status, .partial)
    }

    func testVolumeWithDensityIsEstimated() throws {
        let oil = try XCTUnwrap(FoodCatalog.bundled.food(withID: "olive-oil"))
        let result = NutritionEngine.evaluate(food: oil, quantity: 10, unit: .milliliter)
        // 10 ml × 0.91 g/ml = 9.1 g → 884 × 0.091 = 80.444 kcal
        XCTAssertEqual(result.basisAmount ?? 0, 9.1, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.energyKcal ?? 0, 80.444, accuracy: 1e-9)
        XCTAssertEqual(result.status, .estimated)
    }

    func testTablespoonUsesFoodSpecificPortion() throws {
        let butter = try XCTUnwrap(FoodCatalog.bundled.food(withID: "butter"))
        let result = NutritionEngine.evaluate(food: butter, quantity: 2, unit: .tablespoon)
        XCTAssertEqual(result.basisAmount ?? 0, 28.4, accuracy: 1e-9)
        XCTAssertEqual(result.status, .estimated)
    }

    func testTeaspoonDerivesDensityFromTablespoonPortion() throws {
        // Peanut butter: 1 tbsp = 16 g → 1 tsp (5 ml) = 16/15 × 5 g.
        let peanutButter = try XCTUnwrap(FoodCatalog.bundled.food(withID: "peanut-butter"))
        let result = NutritionEngine.evaluate(food: peanutButter, quantity: 1, unit: .teaspoon)
        XCTAssertEqual(result.basisAmount ?? 0, 16.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(result.status, .estimated)
    }

    func testPieceUsesTypicalWeightAndIsEstimated() throws {
        let egg = try XCTUnwrap(FoodCatalog.bundled.food(withID: "egg-whole-raw"))
        let result = NutritionEngine.evaluate(food: egg, quantity: 2, unit: .piece)
        XCTAssertEqual(result.basisAmount ?? 0, 100, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.energyKcal ?? 0, 143, accuracy: 1e-9)
        XCTAssertEqual(result.status, .estimated)
    }

    func testPieceWithoutTypicalWeightNeedsInformation() {
        let result = NutritionEngine.evaluate(food: testFood, quantity: 1, unit: .slice)
        XCTAssertEqual(result.issue, .needsPortionWeight(.slice))
        XCTAssertNil(result.macros)
    }

    func testMillilitresOnPer100mlFoodAreExact() {
        let juice = FoodItem(id: "j", name: "Juice", basis: .per100ml, per100: Macros(energyKcal: 45, protein: 0.5, carbohydrates: 10, fat: 0), source: .userEntered)
        let result = NutritionEngine.evaluate(food: juice, quantity: 0.25, unit: .liter)
        XCTAssertEqual(result.basisAmount ?? 0, 250, accuracy: 1e-9)
        XCTAssertEqual(result.macros?.energyKcal ?? 0, 112.5, accuracy: 1e-9)
        XCTAssertEqual(result.status, .complete)
    }

    func testGramsOnPer100mlFoodWithoutDensityNeedsDensity() {
        let juice = FoodItem(id: "j", name: "Juice", basis: .per100ml, per100: Macros(energyKcal: 45), source: .userEntered)
        XCTAssertEqual(NutritionEngine.evaluate(food: juice, quantity: 100, unit: .gram).issue, .needsDensity)
    }

    func testCupIsApproximateEvenForLiquids() {
        let juice = FoodItem(id: "j", name: "Juice", basis: .per100ml, per100: Macros(energyKcal: 50), source: .userEntered)
        let result = NutritionEngine.evaluate(food: juice, quantity: 1, unit: .cup)
        XCTAssertEqual(result.basisAmount ?? 0, 240, accuracy: 1e-9)
        XCTAssertEqual(result.status, .estimated)
    }

    func testServingsUseDeclaredServingSize() {
        var bar = testFood
        bar.servingSize = 40
        let result = NutritionEngine.evaluate(food: bar, quantity: 0.5, unit: .serving)
        XCTAssertEqual(result.basisAmount ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(result.status, .complete)
        XCTAssertEqual(NutritionEngine.evaluate(food: testFood, quantity: 1, unit: .serving).issue, .needsServingSize)
    }

    func testInvalidQuantityIsRejected() {
        XCTAssertEqual(NutritionEngine.evaluate(food: testFood, quantity: 0, unit: .gram).issue, .invalidQuantity)
        XCTAssertEqual(NutritionEngine.evaluate(food: testFood, quantity: -5, unit: .gram).issue, .invalidQuantity)
    }

    // MARK: Manual recipe values

    func testManualRecipeValuesArePreservedUntilRecalculated() throws {
        var recipe = RecipeContent(title: "R", ingredients: [ingredient(testFood, 100, .gram)], servings: 2)
        let manual = Macros(energyKcal: 321, protein: 12, carbohydrates: 30, fat: 9)
        recipe.nutritionMode = .manual(perServing: manual, source: .userEntered)

        // Editing ingredients does not overwrite manual values…
        recipe.ingredients[0].quantity = 500
        let shown = NutritionEngine.effective(recipe)
        XCTAssertTrue(shown.isManual)
        XCTAssertEqual(shown.perServing, manual)
        XCTAssertEqual(shown.total.energyKcal, 642, accuracy: 1e-9)

        // …and survive an encode/decode round trip (closing and reopening the recipe).
        let decoded = try CoreJSON.decode(RecipeContent.self, from: CoreJSON.encode(recipe))
        XCTAssertEqual(NutritionEngine.effective(decoded).perServing, manual)

        // Recalculating switches back to the ingredients.
        recipe.nutritionMode = .calculated
        XCTAssertEqual(NutritionEngine.effective(recipe).perServing?.energyKcal ?? 0, 500, accuracy: 1e-9)
    }

    // MARK: Diary portions

    func testRecipePortionByServingsAndByWeight() {
        let total = Macros(energyKcal: 800, protein: 40, carbohydrates: 80, fat: 30)
        let perServing = total.scaled(by: 0.25)
        let half = NutritionEngine.recipePortion(perServing: perServing, total: total, totalWeightGrams: 1000, status: .complete, quantity: 0.5, unit: .serving)
        XCTAssertEqual(half.macros?.energyKcal ?? 0, 100, accuracy: 1e-9)
        let byWeight = NutritionEngine.recipePortion(perServing: perServing, total: total, totalWeightGrams: 1000, status: .complete, quantity: 250, unit: .gram)
        XCTAssertEqual(byWeight.macros?.energyKcal ?? 0, 200, accuracy: 1e-9)
        let noWeight = NutritionEngine.recipePortion(perServing: perServing, total: total, totalWeightGrams: nil, status: .complete, quantity: 250, unit: .gram)
        XCTAssertEqual(noWeight.issue, .needsTotalWeight)
    }

    func testCustomMealTotalsAndStatus() {
        let components = [
            MealComponent(item: .food(testFood), quantity: 50, unit: .gram),
            MealComponent(item: .quickAdd(Macros(energyKcal: 100, protein: 1, carbohydrates: 20, fat: 1)), quantity: 1, unit: .serving)
        ]
        let meal = LoggedItem.customMeal(id: UUID(), name: "Lunch box", components: components)
        let two = NutritionEngine.portion(of: meal, quantity: 2, unit: .serving)
        XCTAssertEqual(two.macros?.energyKcal ?? 0, 400, accuracy: 1e-9)
        XCTAssertEqual(two.status, .complete)

        let withUnknown = components + [MealComponent(item: .food(testFood), quantity: 1, unit: .slice)]
        let partial = NutritionEngine.mealTotal(withUnknown)
        XCTAssertEqual(partial.status, .partial)
        XCTAssertEqual(partial.incompleteComponents, ["Test food"])
    }

    func testValidationRequiresTitleAndServings() {
        let recipe = RecipeContent(title: "  ", servings: nil)
        XCTAssertEqual(recipe.validationErrors.count, 2)
        XCTAssertTrue(RecipeContent(title: "Ok", servings: 1).validationErrors.isEmpty)
    }
}
