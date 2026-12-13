"""Tests for recipe_text.py (raw text -> review form). Run: python -m unittest -v"""

import unittest

import nutrifit_recipes as nr
from recipe_text import parse_recipe_text

COOKIDOO = """Pollo al curry con arroz
Dificultad
fácil
Tiempo de preparación
15 min
Tiempo total
1 h 10 min
Raciones
4 raciones
Ingredientes
400 g
pechuga de pollo, en dados
1 cebolla, en cuartos
200 g leche de coco
2 cucharaditas de curry en polvo
sal al gusto
Preparación
1. Ponga en el vaso la cebolla y trocee 5 seg/vel 5.
2. Añada el aceite y sofría 5 min/120°C/vel 1.
3. Incorpore el pollo y el resto, y cocine 20 min/100°C/giro inverso/vel cuchara.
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
https://cookidoo.es/recipes/recipe/es-ES/r123456"""

INSTAGRAM = """🥣 Overnight oats de chocolate 😍 ¡Desayuno listo en 5 minutos!
Ingredientes (1 ración):
- 50 g de avena
- 150 ml de leche
- 1 cucharada de cacao puro
Pasos:
Mezcla todo en un tarro.
Deja en la nevera toda la noche.
Macros: 350 kcal | 15 g proteína | 50 g carbohidratos | 9 g grasa
#desayuno #saludable #fit
https://www.instagram.com/p/abc123/"""

ENGLISH = """## High-protein pancakes
A quick breakfast with oats.
Serves 2 | Prep time: 10 min | Cook time: 15 min
**Ingredients**
* 2 eggs
* 40 g oats
**Instructions**
Blend and cook in a pan for 15 minutes.
Per serving: 380 kcal · Protein 30 g · Carbs 35 g · Fat 12 g
https://www.example.com/pancakes"""

CAPTION = """Lentejas exprés
Para 4 personas · 45 minutos
300 g de lentejas
2 zanahorias
1 cebolla
Sofríe la verdura.
Añade las lentejas, cubre de agua y cocina 40 minutos."""


# Real text pasted by the user (2026-12-08), unchanged.
TUNA_BOWL = """330 calories. 50g protein. Quick, easy, and meal preppable. Done in 5 minutes.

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


# Real text pasted by the user (2026-12-08), unchanged.
REESES_BOWL = """Giant Protein Reese’s — The best sweet recipe I’ve done in nearly 300 recipes. If you are anything like me and love Reese’s and that combination between chocolate and peanut butter, this delivers. Not only is it absolutely tasty, there’s only four simple ingredients. The macros are incredible and beats what you get from the store.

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


# Real text pasted by the user (2026-12-13), unchanged.
NUGGETS = """Crispy, high-protein chicken nuggets made in 15 minutes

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


class RecipeTextTests(unittest.TestCase):
    def test_real_nuggets_post(self):
        result = parse_recipe_text(NUGGETS)
        form = result.form
        self.assertEqual(form["name"], "Crispy, high-protein chicken nuggets made in 15 minutes")
        self.assertEqual(form["total_minutes"], "15", "«made in 15 minutes»")
        self.assertEqual(form["description"], "Eating in a calorie deficit doesn’t mean eating boring, bland food.")
        self.assertEqual(form["servings"], "2", "«serves 2», not the 23 nuggets")
        ingredients = form["ingredients"].splitlines()
        self.assertEqual(len(ingredients), 17, "both named sections, without their headings")
        self.assertEqual(ingredients[0], "450g (1lb) lean chicken breast mince / ground chicken")
        self.assertIn("Optional: pinch of chilli flakes or cayenne", ingredients)
        self.assertEqual(ingredients[10], "150g (⅔ cup) 0% Greek yogurt")
        self.assertEqual(len(form["instructions"].splitlines()), 5, "the long macros heading is not a step")
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("440", "60", "40", "5"))
        self.assertEqual(form["nutrition_basis"], "perServing", "«MACROS PER SERVING»")
        self.assertEqual(result.to_check, [])

    def test_a_title_in_capitals_stays_the_title(self):
        form = parse_recipe_text("TORTILLA DE PATATAS\n4 huevos\n500 g patatas\nBate los huevos y cuaja la tortilla.").form
        self.assertEqual(form["name"], "TORTILLA DE PATATAS")
        self.assertEqual(form["ingredients"].splitlines(), ["4 huevos", "500 g patatas"])

    def test_named_sections_in_spanish(self):
        form = parse_recipe_text("Empanada\nPARA LA MASA:\n500 g de harina\n2 huevos\nPara el relleno:\n1 cebolla\n200 g de atún\nPasos\nAmasa.").form
        self.assertEqual(form["ingredients"].splitlines(), ["500 g de harina", "2 huevos", "1 cebolla", "200 g de atún"])

    def test_real_reeses_bowl_post(self):
        result = parse_recipe_text(REESES_BOWL)
        form = result.form
        self.assertEqual(form["name"], "Giant Protein Reese’s", "the name before « — » in the first paragraph")
        self.assertTrue(form["description"].startswith("The best sweet recipe I’ve done in nearly 300 recipes."))
        self.assertEqual(form["servings"], "1", "«Makes 1 Giant Bowl»")
        self.assertEqual(form["ingredients"].splitlines(), [
            "60g Greek yogurt (⅓ cup)",
            "1 scoop Vanilla protein powder (approx. 30g–35g)",
            "32g Peanut butter powder (¼ cup)",
            "14g Milk chocolate chips (1 tbsp)",
        ])
        parsed = nr.parse_ingredients(form["ingredients"])
        self.assertEqual([(i["quantity"], i["unit"]) for i in parsed], [(60, "g"), (1, None), (32, "g"), (14, "g")])
        self.assertEqual(len(form["instructions"].splitlines()), 4)
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("342", "51,5", "19", "9"),
                         "«~342 cals», «~51.5g»")
        self.assertEqual(form["nutrition_basis"], "perServing")
        self.assertEqual(form["total_minutes"], "", "«freeze for about 20 minutes» is part of a step")
        self.assertEqual(result.to_check, ["Tiempo: no encontrado"])

    def test_name_then_quantity_ingredients(self):
        form = parse_recipe_text("Bizcocho\nIngredientes\nHarina: 200 g\nAzúcar - 100 g\nHuevos: 3\nSal\nPasos\nMezcla todo.").form
        self.assertEqual(form["ingredients"].splitlines(), ["200 g Harina", "100 g Azúcar", "3 Huevos", "Sal"])

    def test_real_tuna_bowl_post(self):
        result = parse_recipe_text(TUNA_BOWL)
        form = result.form
        self.assertEqual(form["name"], "", "the text has no recipe name: nothing is invented")
        self.assertIn("Título: no encontrado", result.to_check)
        self.assertEqual(form["description"].splitlines(), [
            "330 calories. 50g protein. Quick, easy, and meal preppable. Done in 5 minutes.",
            "Make a few at once and they’ll keep 3–4 days in the fridge.",
        ])
        self.assertEqual(form["servings"], "1", "«Ingredients (1 bowl)»")
        self.assertEqual(form["total_minutes"], "5", "«Done in 5 minutes»")
        ingredients = form["ingredients"].splitlines()
        self.assertEqual(len(ingredients), 11, "«Dressing:» is a sub-heading, not an ingredient")
        self.assertEqual(ingredients[0], "1 tin/can tuna in spring water (5oz), drained well")
        self.assertEqual(ingredients[-1], "Salt + pepper")
        steps = form["instructions"].splitlines()
        self.assertEqual(len(steps), 5, "«How to make it:» starts the steps")
        self.assertTrue(steps[0].startswith("1. Scoop the seeds"))
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("330", "50", "22", "4"))
        self.assertEqual(form["nutrition_basis"], "perServing", "«Macros (per bowl)»")
        self.assertEqual(result.to_check, ["Título: no encontrado"])

    def test_numbered_steps_without_a_heading_are_not_ingredients(self):
        form = parse_recipe_text(
            "Tortilla\nIngredients\n4 eggs\n1 onion\n1. Beat the eggs with a pinch of salt and set aside.\n2. Fry the onion slowly until soft."
        ).form
        self.assertEqual(form["ingredients"].splitlines(), ["4 eggs", "1 onion"])
        self.assertEqual(len(form["instructions"].splitlines()), 2)

    def test_cookidoo_page(self):
        result = parse_recipe_text(COOKIDOO)
        form = result.form
        self.assertEqual(form["name"], "Pollo al curry con arroz")
        self.assertEqual(form["servings"], "4")
        self.assertEqual((form["prep_minutes"], form["cook_minutes"], form["total_minutes"]), ("15", "", "70"))
        self.assertEqual(form["ingredients"].splitlines(), [
            "400 g pechuga de pollo, en dados", "1 cebolla, en cuartos", "200 g leche de coco",
            "2 cucharaditas de curry en polvo", "sal al gusto",
        ])
        self.assertEqual(len(form["instructions"].splitlines()), 3)
        self.assertIn("giro inverso", form["instructions"], "steps keep their Thermomix settings and times")
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("463", "31", "37", "21"),
                         "kcal not kJ; total fat not saturated fat")
        self.assertEqual(form["nutrition_basis"], "perServing")
        self.assertTrue(form["thermomix"])
        self.assertEqual((form["source_url"], form["source_platform"]), ("https://cookidoo.es/recipes/recipe/es-ES/r123456", "Cookidoo"))
        self.assertEqual(form["description"], "", "Dificultad / fácil are ignored")
        self.assertEqual(result.to_check, [])
        self.assertEqual(form["source_text"], COOKIDOO)

    def test_instagram_caption(self):
        result = parse_recipe_text(INSTAGRAM)
        form = result.form
        self.assertEqual(form["name"], "🥣 Overnight oats de chocolate 😍 ¡Desayuno listo en 5 minutos!",
                         "a title that mentions a time is still the title")
        self.assertEqual(form["servings"], "1")
        self.assertEqual(form["total_minutes"], "5", "«listo en 5 minutos» in the title is written in the text")
        self.assertEqual(form["ingredients"].splitlines(), ["50 g de avena", "150 ml de leche", "1 cucharada de cacao puro"])
        self.assertEqual(form["instructions"].splitlines(), ["Mezcla todo en un tarro.", "Deja en la nevera toda la noche."])
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("350", "15", "50", "9"))
        self.assertEqual(form["tags"], "desayuno, saludable, fit")
        self.assertEqual(form["category"], "breakfast")
        self.assertEqual(form["source_platform"], "Instagram")
        self.assertFalse(form["thermomix"])
        self.assertEqual(result.to_check, ["Nutrición: comprueba si los valores son por ración o de la receta completa"])

    def test_english_markdown_page(self):
        form = parse_recipe_text(ENGLISH).form
        self.assertEqual(form["name"], "High-protein pancakes")
        self.assertEqual(form["description"], "A quick breakfast with oats.")
        self.assertEqual((form["servings"], form["prep_minutes"], form["cook_minutes"]), ("2", "10", "15"))
        self.assertEqual(form["ingredients"].splitlines(), ["2 eggs", "40 g oats"])
        self.assertEqual(form["instructions"], "Blend and cook in a pan for 15 minutes.")
        self.assertEqual((form["kcal"], form["protein"], form["carbohydrates"], form["fat"]), ("380", "30", "35", "12"))
        self.assertEqual(form["source_platform"], "Web")

    def test_caption_without_headings(self):
        result = parse_recipe_text(CAPTION)
        form = result.form
        self.assertEqual((form["servings"], form["total_minutes"]), ("4", "45"))
        self.assertEqual(form["ingredients"].splitlines(), ["300 g de lentejas", "2 zanahorias", "1 cebolla"])
        self.assertEqual(form["instructions"].splitlines(),
                         ["Sofríe la verdura.", "Añade las lentejas, cubre de agua y cocina 40 minutos."],
                         "a step that mentions a time stays a step")
        self.assertEqual(result.to_check, ["Nutrición: no encontrada"])
        self.assertEqual(form["kcal"], "", "nothing is invented")

    def test_nutrition_per_100_g_is_not_used(self):
        result = parse_recipe_text("Bizcocho\nRaciones: 8\nIngredientes\n3 huevos\nValores nutricionales por 100 g\nEnergía 1500 kJ / 360 kcal\nGrasas 15 g")
        self.assertEqual(result.form["kcal"], "")
        self.assertTrue(any("100 g" in line for line in result.to_check))

    def test_partial_nutrition_and_whole_recipe(self):
        result = parse_recipe_text("Ensalada\nServings: 2\nIngredients\n1 lettuce\nWhole recipe: 500 kcal, protein 12,5 g")
        self.assertEqual((result.form["kcal"], result.form["protein"], result.form["fat"]), ("500", "12,5", ""))
        self.assertEqual(result.form["nutrition_basis"], "wholeRecipe")
        self.assertIn("Nutrición incompleta: falta carbohidratos, grasas", result.to_check)

    def test_times(self):
        cases = {
            "Tiempo total: 1h10": "70", "Total time: 1 hour": "60", "Listo en 1,5 horas": "90", "Aprox. 25 min": "25",
        }
        for line, minutes in cases.items():
            with self.subTest(line=line):
                self.assertEqual(parse_recipe_text(f"Receta\n{line}\nIngredientes\n1 huevo").form["total_minutes"], minutes)
        form = parse_recipe_text("Receta\nPreparación: 10 min · Cocción: 25 min\nIngredientes\n1 huevo\nPreparación\nBate el huevo.").form
        self.assertEqual((form["prep_minutes"], form["cook_minutes"]), ("10", "25"))
        self.assertEqual(form["instructions"], "Bate el huevo.", "«Preparación: 10 min» is a time, «Preparación» the steps")

    def test_servings_in_the_ingredients_heading(self):
        form = parse_recipe_text("Gazpacho\nIngredientes para 6 personas:\n1 kg de tomates").form
        self.assertEqual(form["servings"], "6")
        self.assertEqual(form["ingredients"], "1 kg de tomates")

    def test_sub_headings_in_ingredients_are_skipped(self):
        form = parse_recipe_text("Pasta\nIngredientes\nPara la salsa:\n200 g tomate\nPara la pasta:\n250 g espaguetis").form
        self.assertEqual(form["ingredients"].splitlines(), ["200 g tomate", "250 g espaguetis"])

    def test_title_is_never_a_link_or_hashtags(self):
        form = parse_recipe_text("https://www.tiktok.com/@chef/video/1\n#cena #rapido\nTortilla\nIngredientes\n4 huevos").form
        self.assertEqual(form["name"], "Tortilla")
        self.assertEqual(form["source_platform"], "TikTok")
        self.assertEqual(form["category"], "dinner")

    def test_empty_text(self):
        result = parse_recipe_text("   ")
        self.assertEqual(result.form["name"], "")
        self.assertIn("Título: no encontrado", result.to_check)

    def test_structured_text_saves_as_a_valid_recipe(self):
        for text in (COOKIDOO, INSTAGRAM, ENGLISH, CAPTION):
            with self.subTest(text=text[:20]):
                recipe, _ = nr.build_recipe(parse_recipe_text(text).form)
                self.assertEqual(recipe["sourceText"], text.strip())
                self.assertTrue(recipe["ingredients"])


if __name__ == "__main__":
    unittest.main()
