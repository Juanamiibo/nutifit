import Testing
@testable import NutriFitCore

@Suite("Ingredient parser")
struct IngredientParserTests {
    private func parse(_ text: String) -> IngredientLine? {
        IngredientLineParser.parse(text)
    }

    @Test func quantityUnitAndName() {
        #expect(parse("200 g chickpeas") == IngredientLine(quantity: 200, unit: "g", name: "chickpeas"))
        #expect(parse("250 ml milk") == IngredientLine(quantity: 250, unit: "ml", name: "milk"))
        #expect(parse("1 kg potatoes") == IngredientLine(quantity: 1, unit: "kg", name: "potatoes"))
    }

    @Test func decimalsWithDotOrComma() {
        #expect(parse("1.5 l water") == IngredientLine(quantity: 1.5, unit: "l", name: "water"))
        #expect(parse("1,5 l water") == IngredientLine(quantity: 1.5, unit: "l", name: "water"))
    }

    @Test func fractions() {
        #expect(parse("1/2 tsp salt") == IngredientLine(quantity: 0.5, unit: "tsp", name: "salt"))
        #expect(parse("½ cup rice") == IngredientLine(quantity: 0.5, unit: "cup", name: "rice"))
        #expect(parse("1½ cups rice") == IngredientLine(quantity: 1.5, unit: "cup", name: "rice"))
        #expect(parse("1 1/2 cups flour") == IngredientLine(quantity: 1.5, unit: "cup", name: "flour"))
        #expect(parse("1 ½ tbsp oil") == IngredientLine(quantity: 1.5, unit: "tbsp", name: "oil"))
    }

    @Test func unitAttachedToNumber() {
        #expect(parse("200g rice") == IngredientLine(quantity: 200, unit: "g", name: "rice"))
        #expect(parse("1.5kg chicken") == IngredientLine(quantity: 1.5, unit: "kg", name: "chicken"))
    }

    @Test func countWithoutUnit() {
        #expect(parse("2 eggs") == IngredientLine(quantity: 2, unit: nil, name: "eggs"))
        #expect(parse("3 cloves") == IngredientLine(quantity: 3, unit: nil, name: "cloves"))
    }

    @Test func spanishUnitsAndConnector() {
        #expect(parse("200 gramos de garbanzos") == IngredientLine(quantity: 200, unit: "g", name: "garbanzos"))
        #expect(parse("2 cucharadas de aceite") == IngredientLine(quantity: 2, unit: "tbsp", name: "aceite"))
        #expect(parse("1 pizca sal") == IngredientLine(quantity: 1, unit: "pinch", name: "sal"))
        #expect(parse("1 ración arroz") == IngredientLine(quantity: 1, unit: "serving", name: "arroz"))
    }

    @Test func textWithoutQuantityIsKeptAsName() {
        #expect(parse("Salt and pepper to taste") == IngredientLine(name: "Salt and pepper to taste"))
        #expect(parse("g chickpeas") == IngredientLine(name: "g chickpeas"))
        #expect(parse("2-3 tomatoes") == IngredientLine(name: "2-3 tomatoes"))
    }

    @Test func onlyANumberIsKeptAsText() {
        #expect(parse("200") == IngredientLine(name: "200"))
    }

    @Test func bulletsAndBlankLinesAreIgnored() {
        let lines = IngredientLineParser.parseList("- 200 g rice\n\n  • 2 eggs  \n* salt\n")
        #expect(lines == [
            IngredientLine(quantity: 200, unit: "g", name: "rice"),
            IngredientLine(quantity: 2, unit: nil, name: "eggs"),
            IngredientLine(name: "salt")
        ])
        #expect(IngredientLineParser.parse("   ") == nil)
    }

    @Test func formatRoundTrips() {
        let text = "200 g chickpeas\n1.5 l water\n0.5 tsp salt\n2 eggs\nPepper"
        let lines = IngredientLineParser.parseList(text)
        #expect(IngredientLineParser.format(lines) == text)
        #expect(IngredientLineParser.parseList(IngredientLineParser.format(lines)) == lines)
    }

    @Test func quantityFormatting() {
        #expect(IngredientLineParser.format(200) == "200")
        #expect(IngredientLineParser.format(1.5) == "1.5")
        #expect(IngredientLineParser.format(1.0 / 3.0) == "1/3")
        #expect(IngredientLineParser.format(5.0 / 3.0) == "1 2/3")
        #expect(IngredientLineParser.parse("1 2/3 cup rice")?.quantity == 1 + 2.0 / 3.0)
        #expect(IngredientLineParser.format(0.125) == "0.125")
    }
}
