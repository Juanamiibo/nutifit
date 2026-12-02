import Testing
@testable import NutriFitCore

@Suite("Recipe form")
struct RecipeFormTests {
    @Test func decimalsAcceptDotAndComma() throws {
        #expect(try NumberInput.decimal("12.5", field: "X") == 12.5)
        #expect(try NumberInput.decimal(" 12,5 ", field: "X") == 12.5)
        #expect(try NumberInput.decimal("0", field: "X") == 0)
        #expect(try NumberInput.decimal("", field: "X") == nil)
    }

    @Test(arguments: ["abc", "1.2.3", "1,2.3", "-5", "12 g", "1e5"])
    func invalidDecimalsAreRejected(text: String) {
        #expect(throws: NutriFitError.self) { try NumberInput.decimal(text, field: "X") }
    }

    @Test func integers() throws {
        #expect(try NumberInput.integer("45", field: "X") == 45)
        #expect(try NumberInput.integer("", field: "X") == nil)
        #expect(throws: NutriFitError.self) { try NumberInput.integer("4.5", field: "X") }
    }

    @Test func formBuildsAValidatedDraft() throws {
        var form = RecipeForm()
        form.title = " Lentil stew "
        form.category = .meals
        form.prepMethod = .thermomix
        form.mealType = .lunch
        form.servings = 4
        form.prepMinutes = "45"
        form.ingredients = "300 g lentils\n\n2 carrots"
        form.nutritionBasis = .wholeRecipe
        form.energyKcal = "1800"
        form.protein = "100"
        form.carbohydrates = "240,5"
        form.fat = "40"

        let draft = try form.makeDraft()
        #expect(draft.title == "Lentil stew")
        #expect(draft.prepMinutes == 45)
        #expect(draft.prepMethod == .thermomix)
        #expect(draft.ingredients.map(\.text) == ["300 g lentils", "2 carrots"])
        #expect(draft.nutrition == RecipeNutrition(
            values: Nutrients(energyKcal: 1800, protein: 100, carbohydrates: 240.5, fat: 40),
            basis: .wholeRecipe
        ))
    }

    @Test func emptyNutritionMeansUnknown() throws {
        var form = RecipeForm()
        form.title = "Soup"
        #expect(try form.makeDraft().nutrition == nil)
    }

    @Test func partialNutritionIsAnError() {
        var form = RecipeForm()
        form.title = "Soup"
        form.energyKcal = "300"
        #expect(throws: NutriFitError.self) { try form.makeDraft() }
    }

    @Test func formRoundTripsADraft() throws {
        let draft = try RecipeDraft(
            title: "Overnight oats",
            summary: "Quick",
            category: .breakfasts,
            mealType: .breakfast,
            servings: 2,
            prepMinutes: 5,
            ingredients: IngredientLineParser.parseList("80 g oats\n200 ml milk\n1/3 cup yogurt"),
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 350.5, protein: 15.25, carbohydrates: 50, fat: 9), basis: .perServing),
            source: "Mum",
            isFavorite: true
        ).validated()
        let rebuilt = try RecipeForm(draft: draft).makeDraft()
        #expect(rebuilt.title == draft.title)
        #expect(rebuilt.nutrition == draft.nutrition)
        #expect(rebuilt.ingredients.map(\.text) == ["80 g oats", "200 ml milk", "1/3 cup yogurt"])
        #expect(rebuilt.isFavorite)
        #expect(rebuilt.prepMinutes == 5)
    }

    @Test func unchangedNutritionKeepsFullPrecision() throws {
        let exact = RecipeNutrition(
            values: Nutrients(energyKcal: 121.05735, protein: 33.3333333, carbohydrates: 0.1234567, fat: 13.69470),
            basis: .wholeRecipe
        )
        var form = RecipeForm(draft: RecipeDraft(title: "Oil", nutrition: exact))
        #expect(form.energyKcal == "121.057")
        #expect(form.protein == "33.333")
        #expect(try form.makeDraft().nutrition == exact, "Untouched fields keep the stored values")

        form.energyKcal = "130"
        #expect(try form.makeDraft().nutrition?.values.energyKcal == 130)
        #expect(try form.makeDraft().nutrition?.values.protein == 33.333, "Edited form uses the typed values")
    }

    @Test func numberTextNeverUsesFractions() {
        #expect(NumberInput.text(100.0 / 3.0) == "33.333")
        #expect(NumberInput.text(12.5) == "12.5")
        #expect(NumberInput.text(200.0) == "200")
        #expect(NumberInput.text(Double?.none) == "")
    }
}
