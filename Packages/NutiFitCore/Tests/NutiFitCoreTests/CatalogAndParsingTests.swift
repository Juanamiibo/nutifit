import XCTest
@testable import NutiFitCore

final class FoodCatalogTests: XCTestCase {

    func testBundledCatalogLoadsAndIsValid() {
        let catalog = FoodCatalog.bundled
        XCTAssertGreaterThan(catalog.foods.count, 60)
        XCTAssertEqual(Set(catalog.foods.map(\.id)).count, catalog.foods.count, "Catalog ids must be unique")
        for food in catalog.foods {
            XCTAssertTrue(food.per100.isValid, food.id)
            XCTAssertEqual(food.source.kind, .localCatalog)
            XCTAssertNotNil(food.source.detail, "\(food.id) needs its USDA reference")
            // Energy must be plausible given the macros (Atwater 4/4/9 ± rounding), catching typos.
            // USDA carbohydrate is "by difference" and includes fibre, so very high-fibre
            // foods (cocoa ≈ 37 g, black pepper ≈ 25 g fibre per 100 g) are exempt.
            let highFibre: Set<String> = ["cocoa-powder", "black-pepper"]
            let atwater = 4 * food.per100.protein + 4 * food.per100.carbohydrates + 9 * food.per100.fat
            if !highFibre.contains(food.id) {
                XCTAssertLessThan(abs(atwater - food.per100.energyKcal), max(25, food.per100.energyKcal * 0.15), "\(food.id) energy looks inconsistent")
            }
            for portion in food.portions { XCTAssertGreaterThan(portion.amount, 0, food.id) }
        }
    }

    func testAmbiguousChickenIsNotChosenAutomatically() {
        // Requirement 7.2: "Chicken" → breast / thigh / drumstick, user must choose.
        guard case .ambiguous(let matches) = FoodCatalog.bundled.resolve("Chicken") else {
            return XCTFail("Chicken must be ambiguous")
        }
        let ids = Set(matches.map(\.food.id))
        XCTAssertTrue(ids.isSuperset(of: ["chicken-breast-raw", "chicken-thigh-raw", "chicken-drumstick-cooked"]))
    }

    func testRawVersusCookedIsAmbiguous() {
        guard case .ambiguous(let matches) = FoodCatalog.bundled.resolve("rice") else {
            return XCTFail("Rice must ask raw vs cooked")
        }
        XCTAssertTrue(Set(matches.map(\.food.id)).isSuperset(of: ["rice-white-uncooked", "rice-white-cooked"]))
    }

    func testUnambiguousExactMatch() {
        XCTAssertEqual(FoodCatalog.bundled.resolve("Olive oil"), .unique(FoodCatalog.bundled.food(withID: "olive-oil")!))
        XCTAssertEqual(FoodCatalog.bundled.resolve("Sal"), .unique(FoodCatalog.bundled.food(withID: "salt")!))
    }

    func testSpanishAndPluralMatching() {
        let results = FoodCatalog.bundled.search("pechugas de pollo")
        XCTAssertTrue(results.prefix(2).contains { $0.food.id.hasPrefix("chicken-breast") })
        XCTAssertEqual(FoodCatalog.bundled.search("tomatoes").first?.food.id, "tomato-raw")
        XCTAssertEqual(FoodCatalog.bundled.search("Huevos").first?.food.id.hasPrefix("egg"), true)
    }

    func testUnknownIngredientIsNotFound() {
        XCTAssertEqual(FoodCatalog.bundled.resolve("Xylophone dust"), .notFound)
    }

    func testDescriptorsAreIgnored() {
        guard case .unique(let food) = FoodCatalog.bundled.resolve("finely chopped onion") else {
            return XCTFail("Onion should resolve")
        }
        XCTAssertEqual(food.id, "onion-raw")
    }
}

final class IngredientLineParserTests: XCTestCase {

    private func parse(_ line: String) -> RecipeIngredient { IngredientLineParser.parse(line) }

    func testGramsAndName() {
        let i = parse("200 g chicken breast")
        XCTAssertEqual(i.quantity, 200)
        XCTAssertEqual(i.unit, .gram)
        XCTAssertEqual(i.name, "Chicken breast")
    }

    func testAttachedUnitAndSpanishDe() {
        let i = parse("200g de harina")
        XCTAssertEqual(i.quantity, 200)
        XCTAssertEqual(i.unit, .gram)
        XCTAssertEqual(i.name, "Harina")
    }

    func testMixedFractionAndUnicodeFractions() {
        XCTAssertEqual(parse("1 1/2 cups flour").quantity, 1.5)
        XCTAssertEqual(parse("1 1/2 cups flour").unit, .cup)
        XCTAssertEqual(parse("½ tsp salt").quantity, 0.5)
        XCTAssertEqual(parse("1½ tbsp honey").quantity, 1.5)
        XCTAssertEqual(parse("0,5 l de leche").quantity, 0.5)
        XCTAssertEqual(parse("0,5 l de leche").unit, .liter)
    }

    func testCountWithoutUnitIsPieces() {
        let i = parse("2 large eggs")
        XCTAssertEqual(i.quantity, 2)
        XCTAssertEqual(i.unit, .piece)
        XCTAssertEqual(i.name, "Large eggs")
    }

    func testSpanishUnits() {
        let garlic = parse("3 dientes de ajo")
        XCTAssertEqual(garlic.quantity, 3)
        XCTAssertEqual(garlic.unit, .clove)
        XCTAssertEqual(garlic.name, "Ajo")
        XCTAssertEqual(parse("2 cucharadas de aceite de oliva").unit, .tablespoon)
        XCTAssertEqual(parse("1 cucharadita de canela").unit, .teaspoon)
    }

    func testToTasteHasNoQuantity() {
        let i = parse("Salt and pepper to taste")
        XCTAssertNil(i.quantity)
        XCTAssertNil(i.unit)
        XCTAssertEqual(i.name, "Salt and pepper")
        XCTAssertEqual(i.note, "To taste")
        XCTAssertNil(parse("Sal al gusto").quantity)
    }

    func testRangeIsNotResolvedAutomatically() {
        let i = parse("1-2 tbsp olive oil")
        XCTAssertNil(i.quantity, "A range must not be turned into a number")
        XCTAssertEqual(i.unit, .tablespoon)
        XCTAssertEqual(i.name, "Olive oil")
        XCTAssertTrue(i.note?.contains("1–2") ?? false)
    }

    func testCanWithParentheticalWeight() {
        let i = parse("1 (400 g) can chopped tomatoes")
        XCTAssertEqual(i.quantity, 400)
        XCTAssertEqual(i.unit, .gram)
        XCTAssertEqual(i.name, "Chopped tomatoes")
    }

    func testMultiplier() {
        let i = parse("2 x 150 g salmon fillets")
        XCTAssertEqual(i.quantity, 300)
        XCTAssertEqual(i.unit, .gram)
    }

    func testBulletsAndPreparationNotes() {
        let i = parse("• 150 g chicken breast, diced")
        XCTAssertEqual(i.quantity, 150)
        XCTAssertEqual(i.name, "Chicken breast")
        XCTAssertEqual(i.note, "diced")
        XCTAssertEqual(parse("▢ 100 ml milk").unit, .milliliter)
    }

    func testOptionalKeepsQuantity() {
        let i = parse("50 g walnuts (optional)")
        XCTAssertEqual(i.quantity, 50)
        XCTAssertEqual(i.note, "Optional")
        XCTAssertEqual(i.name, "Walnuts")
    }

    func testPinch() {
        let i = parse("a pinch of salt")
        XCTAssertEqual(i.quantity, 1)
        XCTAssertEqual(i.unit, .pinch)
        XCTAssertEqual(i.name, "Salt")
    }

    func testLooksLikeIngredient() {
        XCTAssertTrue(IngredientLineParser.looksLikeIngredient("200 g pasta"))
        XCTAssertTrue(IngredientLineParser.looksLikeIngredient("- 2 eggs"))
        XCTAssertFalse(IngredientLineParser.looksLikeIngredient("1. Preheat the oven to 180 °C and grease a tin."))
        XCTAssertFalse(IngredientLineParser.looksLikeIngredient("This is my favourite breakfast"))
    }

    func testDurationParsing() {
        XCTAssertEqual(DurationParser.minutes(fromISO8601: "PT1H30M"), 90)
        XCTAssertEqual(DurationParser.minutes(fromISO8601: "PT20M"), 20)
        XCTAssertEqual(DurationParser.minutes(fromISO8601: "P0DT0H45M"), 45)
        XCTAssertEqual(DurationParser.minutes(fromText: "1 h 20 min"), 80)
        XCTAssertEqual(DurationParser.minutes(fromText: "45 minutos"), 45)
        XCTAssertEqual(DurationParser.minutes(fromText: "1h30"), 90)
    }
}
