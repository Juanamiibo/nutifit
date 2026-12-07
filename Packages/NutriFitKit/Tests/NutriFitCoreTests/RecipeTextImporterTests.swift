import Testing
@testable import NutriFitCore

@Suite("Recipe text import")
struct RecipeTextImporterTests {
    @Test func spanishRecipeWithHeadings() {
        let text = """
        Lentejas con chorizo
        Para 4 personas · 45 minutos
        Ingredientes:
        - 300 g de lentejas
        - 1 chorizo
        - 2 zanahorias
        Preparación:
        1. Sofríe la verdura.
        2. Añade las lentejas y el chorizo y cubre de agua.
        3. Cocina 40 minutos.
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title == "Lentejas con chorizo")
        #expect(result.draft.servings == 4)
        #expect(result.draft.prepMinutes == 45)
        #expect(result.draft.ingredients.map(\.text) == ["300 g lentejas", "1 chorizo", "2 zanahorias"])
        #expect(result.draft.instructions.split(separator: "\n").count == 3)
        #expect(result.draft.instructions.contains("Cocina 40 minutos."), "Steps keep their own times")
        #expect(result.missing == ["Nutrition"])
    }

    @Test func englishCaptionWithoutHeadings() {
        let text = """
        High-protein overnight oats 🥣
        Serves 2
        60 g oats
        200 ml milk
        1 banana
        Mix everything and leave it in the fridge overnight.
        https://www.instagram.com/p/abc123/
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title == "High-protein overnight oats 🥣")
        #expect(result.draft.servings == 2)
        #expect(result.draft.ingredients.count == 3)
        #expect(result.draft.instructions == "Mix everything and leave it in the fridge overnight.")
        #expect(result.draft.source == "https://www.instagram.com/p/abc123/")
        #expect(result.missing.contains("Nutrition"))
        #expect(!result.missing.contains("Servings"))
    }

    @Test func nutritionIsReadWhenWrittenOut() throws {
        let text = """
        Protein pancakes
        Ingredients
        2 eggs
        40 g oats
        Instructions
        Blend and cook in a pan.
        Per serving: 380 kcal · Protein 30 g · Carbs 35 g · Fat 12 g
        """
        let result = RecipeTextImporter.parse(text)
        let nutrition = try #require(result.draft.nutrition)
        #expect(nutrition.values == Nutrients(energyKcal: 380, protein: 30, carbohydrates: 35, fat: 12))
        #expect(nutrition.basis == .perServing)
        #expect(result.missing.contains("Check that the nutrition values are per serving"))
    }

    @Test func partialNutritionIsNotUsed() {
        let result = RecipeTextImporter.parse("Soup\n500 ml water\nCalorías: 120\nBoil.")
        #expect(result.draft.nutrition == nil, "Never presents partial data as complete")
        #expect(result.missing.contains("Nutrition (only partly found)"))
    }

    @Test func missingFieldsAreReported() {
        let result = RecipeTextImporter.parse("Just a title")
        #expect(result.draft.title == "Just a title")
        #expect(result.missing == ["Nutrition", "Ingredients", "Instructions", "Servings"])
        #expect(result.draft.servings == 1)
        #expect(RecipeTextImporter.parse("   \n  ").missing.first == "Title")
    }

    @Test func numberedStepsAreNotIngredients() {
        let result = RecipeTextImporter.parse("Rice\n200 g rice\n1. Wash the rice.\n2) Cook it.")
        #expect(result.draft.ingredients.map(\.text) == ["200 g rice"])
        #expect(result.draft.instructions == "1. Wash the rice.\n2) Cook it.")
    }

    @Test func timeInHoursAndMinutes() {
        #expect(RecipeTextImporter.minutesValue(in: "1 h 30 min") == 90)
        #expect(RecipeTextImporter.minutesValue(in: "tiempo 2 horas") == 120)
        #expect(RecipeTextImporter.minutesValue(in: "sin tiempo") == nil)
        #expect(RecipeTextImporter.servingsValue(in: "raciones 6") == 6)
    }
}
