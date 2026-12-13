import Foundation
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

    /// Text copied from a Cookidoo page: labels and values on separate lines,
    /// energy in kJ and kcal, and a nutrition section after the steps.
    @Test func cookidooPage() throws {
        let text = """
        Pollo al curry
        Dificultad
        fácil
        Tiempo total
        45 min
        Raciones
        4 raciones
        Ingredientes
        400 g pechuga de pollo
        1 cebolla
        Preparación
        Trocee la cebolla 5 seg/vel 5.
        Añada el pollo y cocine 20 min/100°C/giro inverso.
        Información nutricional
        Por 1 ración
        Calorías
        1938 kJ / 463 kcal
        Proteína
        31 g
        Carbohidratos
        37 g
        Grasas saturadas
        12 g
        Grasa
        21 g
        Fibra
        3 g
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title == "Pollo al curry")
        #expect(result.draft.servings == 4)
        #expect(result.draft.prepMinutes == 45)
        #expect(result.draft.ingredients.map(\.text) == ["400 g pechuga de pollo", "1 cebolla"])
        #expect(result.draft.instructions.split(separator: "\n").count == 2, "Nutrition lines and «Dificultad» are not steps")
        let nutrition = try #require(result.draft.nutrition)
        #expect(nutrition.values == Nutrients(energyKcal: 463, protein: 31, carbohydrates: 37, fat: 21), "kcal, not kJ; fat, not saturated fat")
    }

    /// A real post pasted by the user (2026-12-08): no recipe name, "(1 bowl)",
    /// "How to make it:", a "Dressing:" sub-heading and "50g protein" macros.
    @Test func realTunaBowlPost() throws {
        let text = """
        330 calories. 50g protein. Quick, easy, and meal preppable. Done in 5 minutes.

        Ingredients (1 bowl):
        • 1 tin/can tuna in spring water (5oz), drained well
        • 1 cucumber, seeds scooped out, diced
        • ¼ apple, diced (skin on)
        • 50g (⅓ cup) frozen edamame, defrosted
        • 2 celery stick, diced
        • 3 gherkins/pickles, chopped
        Dressing:
        • 150g (⅔ cup) 0% Greek yogurt
        • 1 tbsp pickle brine (from the jar)
        • Squeeze of lemon
        • ½ tsp Dijon mustard
        • Salt + pepper

        How to make it:
        1. Scoop the seeds out of the cucumber. That’s where the water is, so it won’t go soggy.
        2. Dice the cucumber, apple, celery and gherkins. Toss the apple in a little lemon so it doesn’t brown.
        3. Add the edamame and the well-drained tuna.
        4. Mix the yogurt, pickle brine, lemon, Dijon, salt and pepper until smooth.
        5. Fold it all together, top with dill and everything bagel seasoning.

        Macros (per bowl):
        330 kcal | 50g protein | 22g carbs | 5g fibre | 4g fat

        Make a few at once and they’ll keep 3–4 days in the fridge.
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title.isEmpty, "No recipe name in the text: nothing is invented")
        #expect(result.missing.first == "Title")
        #expect(result.draft.summary == "330 calories. 50g protein. Quick, easy, and meal preppable. Done in 5 minutes.")
        #expect(result.draft.servings == 1)
        #expect(result.draft.prepMinutes == 5)
        #expect(result.draft.ingredients.count == 11, "«Dressing:» is not an ingredient")
        #expect(result.draft.ingredients.last?.name == "Salt + pepper")
        #expect(result.draft.instructions.split(separator: "\n").count == 5)
        let nutrition = try #require(result.draft.nutrition)
        #expect(nutrition.values == Nutrients(energyKcal: 330, protein: 50, carbohydrates: 22, fat: 4))
        #expect(result.draft.notes == "Make a few at once and they’ll keep 3–4 days in the fridge.")
        #expect(!result.missing.contains("Servings"))
    }

    /// A real post pasted by the user (2026-12-08): the name before « — » in the
    /// first paragraph, "Full Recipe (Makes 1 Giant Bowl)", "name — amount"
    /// ingredients and approximate macros ("~342 cals").
    @Test func realReesesBowlPost() throws {
        let text = """
        Giant Protein Reese’s — The best sweet recipe I’ve done in nearly 300 recipes. If you are anything like me and love Reese’s and that combination between chocolate and peanut butter, this delivers. Not only is it absolutely tasty, there’s only four simple ingredients. The macros are incredible and beats what you get from the store.

        Full Recipe (Makes 1 Giant Bowl)
        * Greek yogurt — ⅓ cup / 60g
        * Vanilla protein powder — 1 scoop (approx. 30g–35g)
        * Peanut butter powder — ¼ cup / 32g
        * Milk chocolate chips — 1 tbsp / 14g

        Method:
        1. In a bowl or dish, mix the Greek yogurt, vanilla protein powder, and peanut butter powder together until smooth and creamy.
        2. Melt the chocolate chips in the microwave in 30-second increments (stirring in between) until fully melted.
        3. Spread the melted chocolate evenly over the top of the peanut butter mixture and freeze for about 20 minutes until set.
        4. Crack into that chocolate shell and enjoy!

        Macros & Fibre (Per Bowl — 1 Serving)
        * Calories: ~342 cals
        * Protein: ~51.5g
        * Carbohydrates: ~19g
        * Fat: ~9g
        * Fibre: ~3g
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title == "Giant Protein Reese’s")
        #expect(result.draft.summary.hasPrefix("The best sweet recipe"))
        #expect(result.draft.servings == 1)
        #expect(result.draft.ingredients == [
            IngredientLine(quantity: 60, unit: "g", name: "Greek yogurt (⅓ cup)"),
            IngredientLine(quantity: 1, unit: nil, name: "scoop Vanilla protein powder (approx. 30g–35g)"),
            IngredientLine(quantity: 32, unit: "g", name: "Peanut butter powder (¼ cup)"),
            IngredientLine(quantity: 14, unit: "g", name: "Milk chocolate chips (1 tbsp)")
        ])
        #expect(result.draft.instructions.split(separator: "\n").count == 4)
        #expect(result.draft.prepMinutes == nil, "«freeze for about 20 minutes» is part of a step")
        let nutrition = try #require(result.draft.nutrition)
        #expect(nutrition.values == Nutrients(energyKcal: 342, protein: 51.5, carbohydrates: 19, fat: 9))
    }

    /// A real post pasted by the user (2026-12-13): named ingredient sections
    /// ("NUGGETS (…):", "HIGH-PROTEIN RANCH DIP:"), a time in the title and a long
    /// macros heading.
    @Test func realNuggetsPost() throws {
        let text = """
        Crispy, high-protein chicken nuggets made in 15 minutes

        Eating in a calorie deficit doesn’t mean eating boring, bland food.

        NUGGETS (makes about 23, serves 2):
        * 450g (1lb) lean chicken breast mince / ground chicken
        * 1 medium carrot, finely grated
        * 1 tsp granulated garlic
        * 1 tsp smoked paprika
        * 1 tsp onion powder
        * ½ tsp salt
        * Black pepper
        * Optional: pinch of chilli flakes or cayenne
        * 9 rice paper sheets, cut into smaller pieces
        * Spray oil
        HIGH-PROTEIN RANCH DIP:
        * 150g (⅔ cup) 0% Greek yogurt
        * 1 tbsp fresh dill, chopped
        * 1 small garlic clove, grated
        * ½ tsp onion powder
        * Squeeze of lemon
        * Salt and pepper
        * Optional: splash of milk to loosen

        METHOD:
        1. Grate the carrot into the chicken mince. It adds volume, sweetness and fibre.
        2. Add the seasonings and mix well.
        3. Dip a piece of rice paper in water for 2–3 seconds, add a spoonful of filling and roll it into a parcel.
        4. Spray lightly with oil and air fry at 200°C (390°F) for 15 minutes, flipping halfway. No air fryer? Oven at 200°C for 20–25 minutes, turning once.
        5. While they cook, stir the dip ingredients together.

        MACROS PER SERVING (half the nuggets + half the dip):
        440 kcal | 60g protein | 40g carbs | 5g fat
        """
        let result = RecipeTextImporter.parse(text)
        #expect(result.draft.title == "Crispy, high-protein chicken nuggets made in 15 minutes")
        #expect(result.draft.prepMinutes == 15)
        #expect(result.draft.servings == 2, "«serves 2», not the 23 nuggets")
        #expect(result.draft.ingredients.count == 17)
        #expect(result.draft.ingredients.first == IngredientLine(quantity: 450, unit: "g", name: "(1lb) lean chicken breast mince / ground chicken"))
        #expect(result.draft.instructions.split(separator: "\n").count == 5, "The macros heading is not a step")
        let nutrition = try #require(result.draft.nutrition)
        #expect(nutrition.values == Nutrients(energyKcal: 440, protein: 60, carbohydrates: 40, fat: 5))
    }

    @Test func aTitleInCapitalsStaysTheTitle() {
        let result = RecipeTextImporter.parse("TORTILLA DE PATATAS\n4 huevos\n500 g patatas\nBate los huevos y cuaja la tortilla.")
        #expect(result.draft.title == "TORTILLA DE PATATAS")
        #expect(result.draft.ingredients.count == 2)
    }

    @Test func nutritionIsNotTakenFromAStep() {
        let result = RecipeTextImporter.parse("Batido\nIngredientes\n1 plátano\nPasos\nAdd 30 g protein powder and blend.\nMacros: 300 kcal · protein 25 g · carbs 40 g · fat 5 g")
        #expect(result.draft.nutrition?.values.protein == 25)
        #expect(result.draft.instructions == "Add 30 g protein powder and blend.")
    }

    @Test func nameThenAmountIngredients() {
        #expect(RecipeTextImporter.quantityFirst("Harina: 200 g") == "200 g Harina")
        #expect(RecipeTextImporter.quantityFirst("- Azúcar - 100 g") == "100 g Azúcar")
        #expect(RecipeTextImporter.quantityFirst("Calories: 342") == "Calories: 342", "metadata stays as it is")
        #expect(RecipeTextImporter.quantityFirst("200 g harina") == "200 g harina")
        #expect(RecipeTextImporter.quantityFirst("Sal") == "Sal")
    }

    @Test func aTimeInAStepIsNotTheRecipeTime() {
        let result = RecipeTextImporter.parse("Lentejas\nIngredientes\n300 g lentejas\nPreparación\nCocina 40 minutos.")
        #expect(result.draft.prepMinutes == nil)
        #expect(result.draft.instructions == "Cocina 40 minutos.")
    }

    @Test func proteinPowderIsAnIngredientNotNutrition() {
        let result = RecipeTextImporter.parse("Batido\nIngredientes\n30 g de proteína en polvo\n200 ml leche\nPasos\nBate todo.")
        #expect(result.draft.ingredients.map(\.name) == ["proteína en polvo", "leche"])
        #expect(result.draft.nutrition == nil)
    }

    @Test func textFilesInCommonEncodings() {
        let text = "Lentejas con chorizo\nPara 4 personas"
        #expect(RecipeTextImporter.decodeText(Data(text.utf8)) == text)
        #expect(RecipeTextImporter.decodeText(Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)) == text, "UTF-8 with BOM (Notepad)")
        #expect(RecipeTextImporter.decodeText(text.data(using: .utf16)!) == text, "UTF-16 with BOM")
        // Windows-1252: "Preparación" with ó = 0xF3 (not valid UTF-8).
        let latin = Data([0x50, 0x72, 0x65, 0x70, 0x61, 0x72, 0x61, 0x63, 0x69, 0xF3, 0x6E])
        #expect(RecipeTextImporter.decodeText(latin) == "Preparación")
    }
}
