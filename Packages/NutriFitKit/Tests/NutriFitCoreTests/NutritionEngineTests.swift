import Foundation
import Testing
@testable import NutriFitCore

private func catalogFood(_ id: String) -> Food {
    guard let food = FoodCatalog.food(id: id) else {
        fatalError("Missing catalog food \(id)")
    }
    return food
}

private func approx(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool {
    abs(a - b) <= tolerance
}

private let chickenBreastRaw = "usda:171077" // 120 kcal, 22.5 P, 0 C, 2.62 F
private let riceWhiteRaw = "usda:168877"     // 365 kcal, 7.13 P, 79.95 C, 0.66 F
private let riceWhiteCooked = "usda:168878"  // 130 kcal
private let wholeMilk = "usda:171265"        // 61 kcal; 1 fl oz = 30.5 g
private let oliveOil = "usda:171413"         // 884 kcal; 1 cup = 216 g
private let egg = "usda:171287"              // 143 kcal; 1 large = 50 g
private let whiteBread = "usda:174924"       // 266 kcal; 1 slice = 29 g
private let onion = "usda:170000"            // no plain volume portion
private let salt = "usda:173468"

@Suite("Nutrition engine")
struct NutritionEngineTests {
    private func line(_ text: String) -> IngredientLine {
        IngredientLineParser.parse(text)!
    }

    @Test func gramsOfAPer100gFood() {
        let result = NutritionEngine.nutrition(of: line("150 g chicken breast"), food: catalogFood(chickenBreastRaw))
        guard case .calculated(let n, let estimated) = result else {
            Issue.record("Expected a calculation, got \(result)")
            return
        }
        #expect(!estimated)
        #expect(approx(n.energyKcal, 180))
        #expect(approx(n.protein, 33.75))
        #expect(approx(n.carbohydrates, 0))
        #expect(approx(n.fat, 3.93))
    }

    @Test func kilogramsAndMilligrams() {
        let food = catalogFood(chickenBreastRaw)
        #expect(NutritionEngine.nutrition(of: line("1.5 kg chicken"), food: food).nutrients?.energyKcal == 1800)
        #expect(approx(NutritionEngine.nutrition(of: line("500 mg chicken"), food: food).nutrients!.energyKcal, 0.6))
    }

    @Test func rawAndCookedRiceDiffer() {
        let raw = NutritionEngine.nutrition(of: line("100 g rice"), food: catalogFood(riceWhiteRaw)).nutrients!
        let cooked = NutritionEngine.nutrition(of: line("100 g rice"), food: catalogFood(riceWhiteCooked)).nutrients!
        #expect(raw.energyKcal == 365)
        #expect(cooked.energyKcal == 130)
        #expect(catalogFood(riceWhiteRaw).state == .raw)
        #expect(catalogFood(riceWhiteCooked).state == .cooked)
    }

    @Test func millilitresOfMilkUseTheMeasuredDensity() {
        let milk = catalogFood(wholeMilk)
        let density = try! #require(milk.densityGramsPerMl)
        #expect(abs(density - 30.5 / 29.5735) < 1e-5, "1 fl oz = 30.5 g, not 29.57 g: 100 ml ≠ 100 g")
        let result = NutritionEngine.nutrition(of: line("250 ml milk"), food: milk)
        guard case .calculated(let n, let estimated) = result else {
            Issue.record("Expected a calculation")
            return
        }
        #expect(estimated, "Volume to mass conversion is flagged as estimated")
        #expect(approx(n.energyKcal, 250 * density * 0.61))
        #expect(abs(n.energyKcal - 157.3) < 0.1)
    }

    @Test func tablespoonOfOliveOil() {
        let oil = catalogFood(oliveOil)
        let n = NutritionEngine.nutrition(of: line("1 tbsp olive oil"), food: oil).nutrients!
        // 15 ml × 0.91298 g/ml = 13.69 g → 121.1 kcal
        #expect(approx(n.energyKcal, 15 * oil.densityGramsPerMl! * 8.84))
        #expect(abs(n.energyKcal - 121.06) < 0.05)
        #expect(abs(n.fat - 13.69) < 0.01)
    }

    @Test func piecesAndSlicesUseUSDAPortionWeights() {
        let eggs = NutritionEngine.nutrition(of: line("2 eggs"), food: catalogFood(egg))
        #expect(eggs == .calculated(Nutrients(energyKcal: 143, protein: 12.56, carbohydrates: 0.72, fat: 9.51), estimated: true))
        let bread = NutritionEngine.nutrition(of: line("2 slices bread"), food: catalogFood(whiteBread)).nutrients!
        #expect(approx(bread.energyKcal, 58 * 2.66))
    }

    @Test func pendingReasons() {
        #expect(NutritionEngine.nutrition(of: line("Salt to taste"), food: catalogFood(salt)) == .pending(.noQuantity))
        #expect(NutritionEngine.nutrition(of: line("200 g mystery"), food: nil) == .pending(.notMatched))
        #expect(NutritionEngine.nutrition(of: line("1 pinch salt"), food: catalogFood(salt)) == .pending(.unsupportedUnit("pinch")))
        #expect(NutritionEngine.nutrition(of: line("1 cup onion"), food: catalogFood(onion)) == .pending(.needsDensity))
        #expect(NutritionEngine.nutrition(of: line("2 chicken breasts"), food: catalogFood(chickenBreastRaw)) == .pending(.needsPieceWeight))
        #expect(NutritionEngine.nutrition(of: line("2 slices chicken"), food: catalogFood(chickenBreastRaw)) == .pending(.needsSliceWeight))
    }

    @Test func per100mlFoods() throws {
        let drink = try Food.manual(name: "Oat drink", basis: .per100ml, per100: Nutrients(energyKcal: 40, protein: 1, carbohydrates: 6.5, fat: 1.5))
        #expect(NutritionEngine.nutrition(of: line("200 ml oat drink"), food: drink) == .calculated(Nutrients(energyKcal: 80, protein: 2, carbohydrates: 13, fat: 3), estimated: false))
        // Grams of a per-100 ml food need a density, which this one does not have.
        #expect(NutritionEngine.nutrition(of: line("200 g oat drink"), food: drink) == .pending(.needsDensity))
    }

    @Test func recipeStatusAndTotals() {
        let complete = NutritionEngine.calculate([
            (line("150 g chicken breast"), catalogFood(chickenBreastRaw)),
            (line("100 g rice"), catalogFood(riceWhiteRaw))
        ])!
        #expect(complete.status == .complete)
        #expect(approx(complete.total.energyKcal, 180 + 365))
        #expect(approx(complete.total.protein, 33.75 + 7.13))
        #expect(approx(complete.perServing(servings: 2).energyKcal, 272.5))

        let estimated = NutritionEngine.calculate([
            (line("150 g chicken breast"), catalogFood(chickenBreastRaw)),
            (line("1 tbsp olive oil"), catalogFood(oliveOil))
        ])!
        #expect(estimated.status == .estimated)

        let partial = NutritionEngine.calculate([
            (line("150 g chicken breast"), catalogFood(chickenBreastRaw)),
            (line("1 tbsp olive oil"), catalogFood(oliveOil)),
            (line("Salt to taste"), catalogFood(salt)),
            (line("1 bay leaf"), nil)
        ])!
        #expect(partial.status == .partial)
        #expect(partial.pendingCount == 2)
        #expect(approx(partial.total.energyKcal, estimated.total.energyKcal), "Pending ingredients add nothing")

        #expect(NutritionEngine.calculate([]) == nil)
    }

    @Test func noIntermediateRounding() {
        // 7 × 10 g of rice: each 36.5 kcal, 0.713 g protein; summed without rounding.
        let items = Array(repeating: (line: line("10 g rice"), food: Optional(catalogFood(riceWhiteRaw))), count: 7)
        let total = NutritionEngine.calculate(items)!.total
        #expect(approx(total.energyKcal, 255.5, 1e-9))
        #expect(approx(total.protein, 4.991, 1e-9))
        #expect(NutritionFormat.grams(total.protein, locale: Locale(identifier: "en_US")) == "5.0 g")
    }

    @Test func servingsChangePerServingOnly() {
        let calc = NutritionEngine.calculate([(line("400 g chicken"), catalogFood(chickenBreastRaw))])!
        #expect(calc.perServing(servings: 4).energyKcal == 120)
        #expect(calc.perServing(servings: 2).energyKcal == 240)
        #expect(calc.total.energyKcal == 480)
    }

    @Test func manualFoodValidation() {
        #expect(throws: NutriFitError.self) {
            try Food.manual(name: " ", basis: .per100g, per100: .zero)
        }
        #expect(throws: NutriFitError.self) {
            try Food.manual(name: "X", basis: .per100g, per100: Nutrients(energyKcal: -1, protein: 0, carbohydrates: 0, fat: 0))
        }
        #expect(throws: NutriFitError.self) {
            try Food.manual(name: "X", basis: .per100g, per100: .zero, pieceGrams: 0)
        }
    }

    @Test func foodEncodingRoundTrips() throws {
        let food = catalogFood(egg)
        #expect(Food.decoded(from: try food.encoded()) == food)
    }
}

@Suite("Food catalog")
struct FoodCatalogTests {
    @Test func catalogIsConsistent() {
        let foods = FoodCatalog.foods
        #expect(foods.count >= 140)
        #expect(Set(foods.map(\.id)).count == foods.count, "Unique ids")
        for food in foods {
            #expect(food.per100.isValid, "\(food.name) has invalid values")
            #expect(food.per100.protein + food.per100.carbohydrates + food.per100.fat <= 100.5, "\(food.name): macros exceed 100 g")
            #expect(food.source == .usda && food.reference.contains("FDC"))
            if let density = food.densityGramsPerMl {
                // Leafy foods are light in a cup (spinach: 1 cup = 30 g).
                #expect((0.1...2.0).contains(density), "\(food.name) density \(density)")
            }
            #expect(food.pieceGrams.map { $0 > 0 } ?? true)
        }
    }

    @Test func valuesMatchUSDA() {
        // Spot checks against the published SR Legacy records.
        #expect(catalogFood("usda:173756").per100 == Nutrients(energyKcal: 378, protein: 20.47, carbohydrates: 62.95, fat: 6.04))
        #expect(catalogFood(egg).per100 == Nutrients(energyKcal: 143, protein: 12.56, carbohydrates: 0.72, fat: 9.51))
        #expect(catalogFood(oliveOil).per100 == Nutrients(energyKcal: 884, protein: 0, carbohydrates: 0, fat: 100))
    }

    @Test func spanishAndEnglishSearch() {
        #expect(FoodCatalog.search("garbanzos cocidos").first?.id == "usda:173757")
        #expect(FoodCatalog.search("huevos").first?.id == egg)
        #expect(FoodCatalog.search("chicken").first?.id == chickenBreastRaw)
        #expect(FoodCatalog.search("Pechuga de pollo").first?.id == chickenBreastRaw)
        #expect(FoodCatalog.search("champiñones").first?.id == "usda:169251")
    }

    @Test func searchOffersAlternativesInsteadOfChoosing() {
        let results = FoodCatalog.search("garbanzos").map(\.id)
        // Dry, boiled and canned chickpeas are all offered; the user picks.
        #expect(Set(["usda:173756", "usda:173757", "usda:173800"]).isSubset(of: Set(results)))
        #expect(FoodCatalog.search("arroz").count >= 4)
    }

    @Test func unknownTermsFindNothing() {
        #expect(FoodCatalog.search("xyzzy").isEmpty)
        #expect(FoodCatalog.search("   ").isEmpty)
    }
}

@Suite("Open Food Facts parsing")
struct OpenFoodFactsTests {
    private let response = """
    {"count": 4, "products": [
      {"code": "8480000123456", "product_name": "Garbanzos cocidos", "brands": "Hacendado, Mercadona",
       "nutriments": {"energy-kcal_100g": 120, "proteins_100g": 7.2, "carbohydrates_100g": "15,5", "fat_100g": 2.1}},
      {"code": "123", "product_name": "Bebida de avena", "nutrition_data_per": "100ml",
       "nutriments": {"energy-kj_100g": 167.36, "proteins_100g": 1, "carbohydrates_100g": 6.5, "fat_100g": 1.5}},
      {"code": "456", "product_name": "Missing fat", "nutriments": {"energy-kcal_100g": 50, "proteins_100g": 1, "carbohydrates_100g": 2}},
      {"code": "789", "product_name": "  ", "nutriments": {"energy-kcal_100g": 50, "proteins_100g": 1, "carbohydrates_100g": 2, "fat_100g": 1}}
    ]}
    """

    @Test func productsWithAllValuesAreParsed() throws {
        let foods = try OpenFoodFacts.parseSearchResponse(Data(response.utf8))
        #expect(foods.count == 2, "Incomplete or unnamed products are skipped")

        let chickpeas = foods[0]
        #expect(chickpeas.id == "off:8480000123456")
        #expect(chickpeas.name == "Garbanzos cocidos (Hacendado)")
        #expect(chickpeas.basis == .per100g)
        #expect(chickpeas.per100 == Nutrients(energyKcal: 120, protein: 7.2, carbohydrates: 15.5, fat: 2.1))
        #expect(chickpeas.source == .openFoodFacts)

        let oatDrink = foods[1]
        #expect(oatDrink.basis == .per100ml)
        #expect(abs(oatDrink.per100.energyKcal - 40) < 1e-9, "kJ converted with 4.184")
    }

    @Test func malformedResponseIsAnError() {
        #expect(throws: NutriFitError.self) {
            try OpenFoodFacts.parseSearchResponse(Data("{\"error\": true}".utf8))
        }
    }

    @Test func searchURLIsEncoded() throws {
        let url = try #require(OpenFoodFacts.searchURL(for: "garbanzos cocidos"))
        #expect(url.absoluteString.hasPrefix("https://world.openfoodfacts.org/cgi/search.pl?"))
        #expect(url.absoluteString.contains("search_terms=garbanzos%20cocidos"))
        #expect(url.absoluteString.contains("json=1"))
    }
}
