"""Tests for nutrifit_recipes.py. Run: python -m unittest -v (in this folder)."""

import json
import shutil
import tempfile
import unittest
from pathlib import Path

import nutrifit_recipes as nr


def form(**values):
    """A valid form; keyword arguments override fields."""
    base = {
        "name": "Pollo al curry",
        "description": "Rápido y suave.",
        "category": "lunch",
        "tags": "rápida, cena",
        "source_url": "https://cookidoo.es/recipes/recipe/es-ES/r123",
        "source_platform": "Cookidoo",
        "servings": "4",
        "prep_minutes": "10",
        "cook_minutes": "25",
        "ingredients": "400 g de pechuga de pollo\n1 cebolla\n200 ml leche de coco\nsal al gusto",
        "instructions": "Trocea la cebolla.\nSofríe 5 min.\nAñade el resto y cocina 20 min.",
        "kcal": "450",
        "protein": "35,5",
        "carbohydrates": "12",
        "fat": "28",
        "nutrition_basis": "perServing",
        "thermomix": True,
    }
    base.update(values)
    return base


class IngredientParserTests(unittest.TestCase):
    """Same cases as IngredientParserTests.swift in the app."""

    def check(self, line, quantity, unit, name):
        parsed = nr.parse_ingredient_line(line)
        self.assertEqual((parsed["quantity"], parsed["unit"], parsed["name"]), (quantity, unit, name), line)

    def test_quantities_and_units(self):
        self.check("200 g chickpeas", 200, "g", "chickpeas")
        self.check("200g chickpeas", 200, "g", "chickpeas")
        self.check("1.5 kg potatoes", 1.5, "kg", "potatoes")
        self.check("1,5 kg patatas", 1.5, "kg", "patatas")
        self.check("1/2 tsp salt", 0.5, "tsp", "salt")
        self.check("½ cucharadita de sal", 0.5, "tsp", "sal")
        self.check("1½ tazas de arroz", 1.5, "cup", "arroz")
        self.check("1 1/2 cups rice", 1.5, "cup", "rice")
        self.check("2 huevos", 2, None, "huevos")
        self.check("3 Cucharadas de aceite de oliva", 3, "tbsp", "aceite de oliva")
        self.check("2 dientes de ajo", 2, "clove", "ajo")
        self.check("1cda de mostaza", 1, "tbsp", "mostaza")
        self.check("2 cdtas de comino", 2, "tsp", "comino")

    def test_unparsed_text_is_kept(self):
        self.check("sal al gusto", None, None, "sal al gusto")
        self.check("- 1 cebolla", 1, None, "cebolla")
        self.check("200", None, None, "200")
        self.check("g de harina", None, None, "g de harina")
        self.check("200 g", 200, None, "g")  # a unit needs a name after it
        self.assertIsNone(nr.parse_ingredient_line("   "))

    def test_list_keeps_original_text(self):
        items = nr.parse_ingredients("400 g de pollo\n\n  • 1 cebolla  \n")
        self.assertEqual([i["text"] for i in items], ["400 g de pollo", "• 1 cebolla"])
        self.assertEqual(items[0]["name"], "pollo")

    def test_format_quantity(self):
        self.assertEqual(nr.format_quantity(200), "200")
        self.assertEqual(nr.format_quantity(1.5), "1.5")
        self.assertEqual(nr.format_quantity(1 / 3), "1/3")
        self.assertEqual(nr.format_quantity(5 / 3), "1 2/3")


class BuildRecipeTests(unittest.TestCase):
    def test_valid_form(self):
        recipe, warnings = nr.build_recipe(form())
        self.assertEqual(warnings, [])
        self.assertEqual(recipe["name"], "Pollo al curry")
        self.assertEqual(recipe["tags"], ["rápida", "cena"])
        self.assertEqual(recipe["servings"], 4)
        self.assertEqual((recipe["prepMinutes"], recipe["cookMinutes"]), (10, 25))
        self.assertEqual(recipe["nutrition"], {"basis": "perServing", "kcal": 450, "protein": 35.5, "carbohydrates": 12, "fat": 28})
        self.assertEqual(len(recipe["ingredients"]), 4)
        self.assertEqual(len(recipe["instructions"]), 3)
        self.assertTrue(recipe["thermomix"])
        self.assertTrue(recipe["imageIsPlaceholder"])

    def test_nutrition_can_be_empty_and_is_never_invented(self):
        recipe, warnings = nr.build_recipe(form(kcal="", protein="", carbohydrates="", fat=""))
        self.assertEqual(warnings, [])
        self.assertEqual(nr.nutrition_status(recipe), "none")
        self.assertIsNone(recipe["nutrition"]["kcal"])

    def test_partial_nutrition_is_kept_with_a_warning(self):
        recipe, warnings = nr.build_recipe(form(protein="", fat=""))
        self.assertEqual(nr.nutrition_status(recipe), "partial")
        self.assertEqual(recipe["nutrition"]["kcal"], 450)
        self.assertIsNone(recipe["nutrition"]["protein"])
        self.assertTrue(any("incompleta" in w for w in warnings))

    def test_optional_times(self):
        recipe, _ = nr.build_recipe(form(prep_minutes="", cook_minutes=""))
        self.assertIsNone(recipe["prepMinutes"])
        self.assertIsNone(recipe["cookMinutes"])
        self.assertIsNone(recipe["totalMinutes"])
        recipe, _ = nr.build_recipe(form(total_minutes="70", source_text="  Texto original  "))
        self.assertEqual((recipe["totalMinutes"], recipe["sourceText"]), (70, "Texto original"))

    def test_errors(self):
        invalid = [
            {"name": "  "},
            {"name": "x" * 151},
            {"servings": ""},
            {"servings": "0"},
            {"servings": "101"},
            {"servings": "2,5"},
            {"prep_minutes": "diez"},
            {"prep_minutes": "1000", "cook_minutes": "500"},
            {"total_minutes": "1441"},
            {"kcal": "-5"},
            {"kcal": "abc"},
            {"protein": "1e3"},
            {"source_url": "cookidoo.es/receta"},
            {"category": "postre"},
            {"nutrition_basis": "per100g"},
        ]
        for values in invalid:
            with self.subTest(values=values), self.assertRaises(nr.RecipeError):
                nr.build_recipe(form(**values))

    def test_warnings(self):
        _, warnings = nr.build_recipe(form(ingredients="", instructions="  \n"))
        self.assertEqual(warnings, ["No hay ingredientes.", "No hay instrucciones."])
        _, warnings = nr.build_recipe(form(kcal="45000"))
        self.assertTrue(any("cero" in w for w in warnings))

    def test_form_round_trip(self):
        recipe, _ = nr.build_recipe(form())
        again, _ = nr.build_recipe(nr.recipe_to_form(recipe), recipe)
        self.assertEqual(again, recipe)

    def test_slug(self):
        self.assertEqual(nr.slugify("Pollo al curry (Thermomix) ñ!"), "pollo-al-curry-thermomix-n")
        self.assertEqual(nr.slugify("🥗"), "receta")


class LibraryTests(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(prefix="nutrifit-test-"))
        self.library = nr.Library(self.folder / "NutriFit Recipes")
        self.picture = self.folder / "Foto Cookidoo.JPEG"
        self.picture.write_bytes(b"\xff\xd8\xff fake jpeg")

    def tearDown(self):
        shutil.rmtree(self.folder)

    def save(self, **values):
        recipe, _ = nr.build_recipe(form(**values))
        return self.library.save(recipe)

    def files(self, sub):
        return sorted(p.name for p in (self.library.root / sub).iterdir() if not p.name.startswith("."))

    def test_new_recipe_gets_ids_file_and_placeholder(self):
        recipe = self.save()
        self.assertEqual(recipe["id"], 1)
        self.assertRegex(recipe["uuid"], r"^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$")
        self.assertEqual(self.files("recipes"), ["0001-pollo-al-curry.json"])
        self.assertEqual(recipe["image"], "images/placeholder.png")
        self.assertTrue((self.library.root / "images/placeholder.png").read_bytes().startswith(b"\x89PNG"))
        on_disk = json.loads((self.library.recipes_dir / "0001-pollo-al-curry.json").read_text(encoding="utf-8"))
        self.assertEqual(on_disk, recipe)
        self.assertEqual(self.save(name="Lentejas")["id"], 2)

    def test_image_is_copied_and_named_after_the_recipe(self):
        recipe, _ = nr.build_recipe(form())
        saved = self.library.save(recipe, image=str(self.picture))
        self.assertEqual(saved["image"], "images/0001-pollo-al-curry.jpg")
        self.assertFalse(saved["imageIsPlaceholder"])
        self.assertEqual((self.library.root / saved["image"]).read_bytes(), self.picture.read_bytes())
        self.assertTrue(self.picture.exists(), "the original is copied, not moved")

    def test_rejected_image(self):
        text_file = self.folder / "notes.txt"
        text_file.write_text("x")
        recipe, _ = nr.build_recipe(form())
        with self.assertRaises(nr.RecipeError):
            self.library.save(recipe, image=str(text_file))
        with self.assertRaises(nr.RecipeError):
            self.library.save(recipe, image=str(self.folder / "missing.jpg"))
        self.assertEqual(self.files("recipes"), [], "nothing is saved when the image is wrong")

    def test_editing_keeps_ids_and_renames_files(self):
        recipe, _ = nr.build_recipe(form())
        first = self.library.save(recipe, image=str(self.picture))
        edited, _ = nr.build_recipe(form(name="Pollo al curry rojo", servings="2"), first)
        saved = self.library.save(edited)
        self.assertEqual((saved["id"], saved["uuid"], saved["createdAt"]), (first["id"], first["uuid"], first["createdAt"]))
        self.assertEqual(saved["servings"], 2)
        self.assertEqual(self.files("recipes"), ["0001-pollo-al-curry-rojo.json"])
        self.assertEqual(self.files("images"), ["0001-pollo-al-curry-rojo.jpg", "placeholder.png"])
        self.assertEqual(saved["image"], "images/0001-pollo-al-curry-rojo.jpg")

    def test_replacing_and_removing_the_image(self):
        recipe, _ = nr.build_recipe(form())
        first = self.library.save(recipe, image=str(self.picture))
        png = self.folder / "otra.png"
        png.write_bytes(b"\x89PNG fake")
        replaced = self.library.save(first, image=str(png))
        self.assertEqual(self.files("images"), ["0001-pollo-al-curry.png", "placeholder.png"])
        same = self.library.save(replaced, image=str(self.library.root / replaced["image"]))
        self.assertEqual(same["image"], "images/0001-pollo-al-curry.png", "choosing its own image again works")
        removed = self.library.save(same, remove_image=True)
        self.assertTrue(removed["imageIsPlaceholder"])
        self.assertEqual(self.files("images"), ["placeholder.png"])

    def test_delete_removes_files_and_never_reuses_the_id(self):
        recipe, _ = nr.build_recipe(form())
        self.library.save(recipe)
        second = self.library.save(nr.build_recipe(form(name="Lentejas"))[0], image=str(self.picture))
        self.library.delete(second["uuid"])
        self.assertEqual(self.files("recipes"), ["0001-pollo-al-curry.json"])
        self.assertEqual(self.files("images"), ["placeholder.png"])
        self.assertEqual(self.save(name="Garbanzos")["id"], 3)
        with self.assertRaises(nr.RecipeError):
            self.library.delete(second["uuid"])

    def test_duplicates(self):
        first = self.save()
        same_name, _ = nr.build_recipe(form(name="POLLO  al cúrry", source_url=""))
        self.assertEqual([(d["id"], why) for d, why in self.library.find_duplicates(same_name)], [(1, "mismo nombre")])
        same_url, _ = nr.build_recipe(form(name="Otro nombre", source_url=first["sourceUrl"] + "/"))
        self.assertEqual([why for _, why in self.library.find_duplicates(same_url)], ["misma URL"])
        different, _ = nr.build_recipe(form(name="Lentejas", source_url=""))
        self.assertEqual(self.library.find_duplicates(different), [])
        self.assertEqual(self.library.find_duplicates(first), [], "a recipe is not its own duplicate")

    def test_index(self):
        self.save()
        self.save(name="Tostadas", category="breakfast", kcal="", protein="", carbohydrates="", fat="")
        (self.library.recipes_dir / "roto.json").write_text("{ no es json", encoding="utf-8")
        index = self.library.write_index()
        on_disk = json.loads(self.library.index_path.read_text(encoding="utf-8"))
        self.assertEqual(on_disk, index)
        self.assertEqual(index["count"], 2)
        self.assertEqual(index["nextId"], 3)
        self.assertEqual([(r["id"], r["name"], r["nutrition"]) for r in index["recipes"]],
                         [(1, "Pollo al curry", "complete"), (2, "Tostadas", "none")])
        self.assertEqual(index["recipes"][1]["file"], "recipes/0002-tostadas.json")
        self.assertEqual(len(index["unreadableFiles"]), 1)

    def test_lost_index_is_rebuilt_from_the_files(self):
        self.save()
        self.save(name="Lentejas")
        self.library.index_path.unlink()
        self.assertEqual(self.library.next_id(), 3)
        self.assertEqual(self.library.write_index()["count"], 2)


if __name__ == "__main__":
    unittest.main()
