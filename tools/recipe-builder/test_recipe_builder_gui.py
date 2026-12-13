"""Drives the real Tkinter window (dialogs replaced by fixed answers).
Run: python -m unittest -v (in this folder). Skipped if there is no display."""

import json
import shutil
import tempfile
import tkinter as tk
import unittest
from pathlib import Path
from unittest import mock

import recipe_builder as rb
from test_recipe_text import CAPTION, COOKIDOO


class RecipeBuilderGuiTests(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(prefix="nutrifit-gui-"))
        try:
            self.app = rb.RecipeBuilder(self.folder / "NutriFit Recipes")
        except tk.TclError as error:
            shutil.rmtree(self.folder)
            self.skipTest(f"no display: {error}")
        self.app.withdraw()
        self.answers = []  # answers for askyesno, in order
        self.messages = []
        patches = [
            mock.patch.object(rb.messagebox, "askyesno", side_effect=self._ask),
            mock.patch.object(rb.messagebox, "showerror", side_effect=lambda _t, m: self.messages.append(("error", m))),
            mock.patch.object(rb.messagebox, "showinfo", side_effect=lambda _t, m: self.messages.append(("info", m))),
        ]
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)

    def tearDown(self):
        self.app.destroy()
        shutil.rmtree(self.folder)

    def _ask(self, _title, message, **_):
        self.messages.append(("ask", message))
        return self.answers.pop(0)

    def paste(self, text):
        self.app.raw.delete("1.0", tk.END)
        self.app.raw.insert("1.0", text)

    def recipes(self):
        return [r for _, r in self.app.library.load()[0]]

    def test_paste_structure_confirm_and_next(self):
        # Paste the raw text and structure it: the review is filled in, nothing saved yet.
        self.paste(COOKIDOO)
        self.app.structure()
        self.assertEqual(self.app.vars["name"].get(), "Pollo al curry con arroz")
        self.assertEqual(self.app.vars["servings"].get(), "4")
        self.assertEqual(self.app.vars["kcal"].get(), "463")
        self.assertTrue(self.app.thermomix.get())
        self.assertIn("✔ 5 ingredientes", self.app.report_text())
        self.assertEqual(self.recipes(), [])

        # Correct one field, then confirm.
        self.app.vars["category"].set("Comida")
        self.app.save()
        self.assertEqual(self.messages, [])
        [saved] = self.recipes()
        self.assertEqual((saved["id"], saved["name"], saved["category"], saved["totalMinutes"]), (1, "Pollo al curry con arroz", "lunch", 70))
        self.assertEqual(saved["ingredients"][0], {"text": "400 g pechuga de pollo, en dados", "quantity": 400, "unit": "g", "name": "pechuga de pollo, en dados"})
        self.assertEqual(saved["sourceText"], COOKIDOO)

        # Ready for the next recipe: everything empty, the list shows the saved one.
        self.assertEqual(self.app.raw.get("1.0", "end-1c"), "")
        self.assertEqual(self.app.vars["name"].get(), "")
        self.assertIsNone(self.app.current)
        self.assertIn("Guardada: 0001", self.app.report_text())
        self.assertEqual(self.app.tree.get_children(), (saved["uuid"],))

        # A text without servings: structured, but saving asks for them.
        self.paste("Tostadas\nIngredientes\n2 rebanadas de pan\nPasos\nTuesta el pan.")
        self.app.structure()
        self.assertIn("⚠ Raciones: no encontradas (obligatorio)", self.app.report_text())
        self.app.save()
        self.assertEqual(self.messages[-1][0], "error")
        self.assertEqual(len(self.recipes()), 1)
        self.app.vars["servings"].set("2")
        self.app.save()  # no nutrition is not a warning: unknown values stay empty
        self.assertEqual(len(self.recipes()), 2)

        # The same recipe pasted again: duplicate warning, the user cancels.
        self.paste(COOKIDOO)
        self.app.structure()
        self.answers = [False]
        self.app.save()
        self.assertIn("mismo nombre", self.messages[-1][1])
        self.assertEqual(len(self.recipes()), 2)

    def test_structuring_again_asks_before_replacing_corrections(self):
        self.paste(CAPTION)
        self.app.structure()
        self.app.vars["name"].set("Lentejas rápidas")  # a correction
        self.answers = [False]
        self.app.structure()
        self.assertEqual(self.app.vars["name"].get(), "Lentejas rápidas", "kept")
        self.answers = [True]
        self.app.structure()
        self.assertEqual(self.app.vars["name"].get(), "Lentejas exprés", "replaced after confirming")

    def test_edit_image_and_delete(self):
        self.paste(CAPTION)
        self.app.structure()
        self.answers = []
        self.app.save()
        [saved] = self.recipes()

        # Edit from the list: the pasted text comes back too.
        self.app.tree.selection_set(saved["uuid"])
        self.app._on_select(None)
        self.assertEqual(self.app.raw.get("1.0", "end-1c"), CAPTION)
        picture = self.folder / "lentejas.png"
        picture.write_bytes(b"\x89PNG fake")
        self.app.pending_image = str(picture)
        self.app.vars["kcal"].set("350")
        self.answers = [True]  # partial nutrition warning
        self.app.save()
        [edited] = self.recipes()
        self.assertEqual((edited["id"], edited["nutrition"]["kcal"], edited["image"]), (1, 350, "images/0001-lentejas-expres.png"))
        self.assertEqual(self.app.current["uuid"], saved["uuid"], "an edited recipe stays open")

        # Unsaved change + Receta nueva asks first.
        self.app.vars["servings"].set("6")
        self.answers = [False]
        self.app.new_recipe()
        self.assertEqual(self.app.vars["servings"].get(), "6")

        # Delete: refused, then confirmed.
        self.answers = [False]
        self.app.delete()
        self.assertEqual(len(self.recipes()), 1)
        self.answers = [True]
        self.app.delete()
        self.assertEqual(self.recipes(), [])
        self.assertFalse((self.app.library.root / edited["image"]).exists())
        index = json.loads(self.app.library.index_path.read_text(encoding="utf-8"))
        self.assertEqual((index["count"], index["nextId"]), (0, 2))


if __name__ == "__main__":
    unittest.main()
