"""NutriFit Recipe Builder: paste the raw text of a recipe, let the program
structure it, review it and confirm, and it is saved as the JSON file NutriFit imports.

Run: double-click "Abrir generador de recetas.bat", or `python recipe_builder.py [folder]`.
Without a folder, recipes are saved in "NutriFit Recipes" next to this file.
Standard library only (Tkinter). See README.md.
"""

from __future__ import annotations

import os
import sys
import tkinter as tk
import traceback
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

import nutrifit_recipes as nr
from recipe_text import parse_recipe_text

APP_TITLE = "NutriFit · Generador de recetas"
DEFAULT_FOLDER_NAME = "NutriFit Recipes"
CATEGORY_LABELS = [""] + list(nr.CATEGORIES.values())
CATEGORY_BY_LABEL = {label: value for value, label in nr.CATEGORIES.items()}
NUTRITION_LABELS = {"complete": "Completa", "partial": "Parcial", "none": "—"}
START_HINT = "Pega el texto de una receta en «1. Texto de la receta» y pulsa «Estructurar» (Ctrl+Enter)."


class RecipeBuilder(tk.Tk):
    def __init__(self, folder: str | Path):
        super().__init__()
        self.library = nr.Library(Path(folder).resolve())
        self.library.ensure_structure()
        self.current: dict | None = None  # recipe being edited (None = new)
        self.pending_image: str | None = None  # picture chosen, copied when saving
        self.remove_image = False
        self.saved_state = None
        self.structured_form: dict | None = None  # review fields as "Estructurar" or loading left them
        self._ignore_selection = False

        self.title(APP_TITLE)
        self.geometry("1440x880")
        self.minsize(1200, 700)
        self._build()
        self.protocol("WM_DELETE_WINDOW", self.close)
        self.bind_all("<Control-s>", lambda _: self.save())
        self.bind_all("<Control-Return>", lambda _: (self.structure(), "break")[1])
        self.bind_all("<Control-n>", lambda _: self.new_recipe())

        self.refresh_list()
        self.new_recipe(ask=False)
        _, problems = self.library.load()
        if problems:
            messagebox.showwarning(APP_TITLE, "Estos archivos no se han podido leer y se ignoran:\n\n" + "\n".join(problems))

    # ------------------------------------------------------------------ layout

    def _build(self):
        panes = ttk.PanedWindow(self, orient=tk.HORIZONTAL)
        panes.pack(fill=tk.BOTH, expand=True, padx=8, pady=(8, 0))
        panes.add(self._build_list(panes), weight=2)
        panes.add(self._build_raw(panes), weight=3)
        panes.add(self._build_form(panes), weight=5)
        self.status = tk.StringVar()
        ttk.Label(self, textvariable=self.status, anchor="w").pack(fill=tk.X, padx=10, pady=6)

    def _build_list(self, parent):
        frame = ttk.Frame(parent, padding=(0, 0, 8, 0))
        ttk.Label(frame, text="Recetas guardadas", font=("Segoe UI", 11, "bold")).pack(anchor="w")
        ttk.Label(frame, text="Buscar").pack(anchor="w", pady=(6, 0))
        self.search = tk.StringVar()
        self.search.trace_add("write", lambda *_: self.refresh_list())
        ttk.Entry(frame, textvariable=self.search).pack(fill=tk.X, pady=(0, 6))

        columns = ("id", "name", "nutrition", "image")
        self.tree = ttk.Treeview(frame, columns=columns, show="headings", selectmode="browse")
        for column, title, width, stretch in [
            ("id", "ID", 44, False), ("name", "Nombre", 150, True), ("nutrition", "Nutrición", 66, False), ("image", "Imagen", 52, False),
        ]:
            self.tree.heading(column, text=title)
            self.tree.column(column, width=width, stretch=stretch, anchor="w" if column == "name" else "center")
        scroll = ttk.Scrollbar(frame, orient=tk.VERTICAL, command=self.tree.yview)
        self.tree.configure(yscrollcommand=scroll.set)
        self.tree.bind("<<TreeviewSelect>>", self._on_select)

        buttons = ttk.Frame(frame)
        buttons.pack(side=tk.BOTTOM, fill=tk.X, pady=(6, 0))
        ttk.Button(buttons, text="Receta nueva", command=self.new_recipe).pack(side=tk.LEFT)
        ttk.Button(buttons, text="Eliminar", command=self.delete).pack(side=tk.LEFT, padx=6)
        ttk.Button(buttons, text="Abrir carpeta", command=self.open_folder).pack(side=tk.RIGHT)
        self.count = tk.StringVar()
        ttk.Label(frame, textvariable=self.count).pack(side=tk.BOTTOM, anchor="w", pady=(4, 0))
        scroll.pack(side=tk.RIGHT, fill=tk.Y)
        self.tree.pack(fill=tk.BOTH, expand=True)
        return frame

    def _build_raw(self, parent):
        frame = ttk.Frame(parent, padding=(8, 0))
        ttk.Label(frame, text="1. Texto de la receta", font=("Segoe UI", 11, "bold")).pack(anchor="w")
        ttk.Label(frame, text="Pega la receta tal cual: Cookidoo, una web, Instagram, TikTok…", foreground="#666").pack(anchor="w", pady=(2, 6))
        buttons = ttk.Frame(frame)
        buttons.pack(side=tk.BOTTOM, fill=tk.X, pady=(6, 0))
        ttk.Button(buttons, text="Pegar y estructurar", command=self.paste_and_structure).pack(side=tk.LEFT)
        ttk.Button(buttons, text="Estructurar ▶", command=self.structure).pack(side=tk.LEFT, padx=6)
        ttk.Button(buttons, text="Borrar texto", command=lambda: self.raw.delete("1.0", tk.END)).pack(side=tk.RIGHT)
        self.raw = self._text(frame, height=20, tab_moves_focus=False)
        self.raw.master.pack(fill=tk.BOTH, expand=True)
        return frame

    def _build_form(self, parent):
        form = ttk.Frame(parent, padding=(8, 0, 0, 0))
        form.columnconfigure(1, weight=1)
        form.columnconfigure(3, weight=1)
        self.vars = {name: tk.StringVar() for name in [
            "name", "category", "tags", "source_url", "source_platform", "servings",
            "prep_minutes", "cook_minutes", "total_minutes", "kcal", "protein", "carbohydrates", "fat",
            "nutrition_basis", "image_label",
        ]}
        self.thermomix = tk.BooleanVar()
        self.heading = tk.StringVar()
        row = 0

        ttk.Label(form, textvariable=self.heading, font=("Segoe UI", 11, "bold")).grid(row=row, column=0, columnspan=4, sticky="w")
        row += 1
        self.report = tk.Text(form, height=6, width=30, wrap="word", font=("Segoe UI", 9), relief="flat", background="#f4f4f4")
        self.report.tag_configure("ok", foreground="#1b7f3b")
        self.report.tag_configure("check", foreground="#b35c00")
        self.report.grid(row=row, column=0, columnspan=4, sticky="ew", pady=(4, 8))
        row += 1

        self._label(form, "Nombre *", row)
        ttk.Entry(form, textvariable=self.vars["name"]).grid(row=row, column=1, columnspan=3, sticky="ew", pady=2)
        row += 1
        self._label(form, "Descripción", row)
        self.description = self._text(form, height=2)
        self.description.master.grid(row=row, column=1, columnspan=3, sticky="ew", pady=2)
        row += 1

        self._label(form, "Categoría", row)
        ttk.Combobox(form, textvariable=self.vars["category"], values=CATEGORY_LABELS, state="readonly", width=12).grid(row=row, column=1, sticky="w", pady=2)
        self._label(form, "Etiquetas", row, column=2)
        ttk.Entry(form, textvariable=self.vars["tags"]).grid(row=row, column=3, sticky="ew", pady=2)
        row += 1
        self._label(form, "URL", row)
        ttk.Entry(form, textvariable=self.vars["source_url"]).grid(row=row, column=1, sticky="ew", pady=2)
        self._label(form, "Plataforma", row, column=2)
        ttk.Combobox(form, textvariable=self.vars["source_platform"], values=nr.PLATFORMS, width=12).grid(row=row, column=3, sticky="w", pady=2)
        row += 1

        numbers = ttk.Frame(form)
        numbers.grid(row=row, column=1, columnspan=3, sticky="w", pady=4)
        self._label(form, "Raciones *", row)
        for key, text in [("servings", None), ("prep_minutes", "Prep. (min)"), ("cook_minutes", "Cocción"), ("total_minutes", "Total")]:
            if text:
                ttk.Label(numbers, text=text).pack(side=tk.LEFT, padx=(12, 4))
            ttk.Entry(numbers, textvariable=self.vars[key], width=5).pack(side=tk.LEFT)
        ttk.Checkbutton(numbers, text="Thermomix", variable=self.thermomix).pack(side=tk.LEFT, padx=(16, 0))
        row += 1

        texts = ttk.Frame(form)
        texts.grid(row=row, column=0, columnspan=4, sticky="nsew", pady=(6, 2))
        form.rowconfigure(row, weight=1)
        texts.columnconfigure(0, weight=2)
        texts.columnconfigure(1, weight=3)
        texts.rowconfigure(1, weight=1)
        ttk.Label(texts, text="Ingredientes (uno por línea)").grid(row=0, column=0, sticky="w")
        ttk.Label(texts, text="Instrucciones (un paso por línea)").grid(row=0, column=1, sticky="w", padx=(8, 0))
        self.ingredients = self._text(texts)
        self.ingredients.master.grid(row=1, column=0, sticky="nsew")
        self.instructions = self._text(texts)
        self.instructions.master.grid(row=1, column=1, sticky="nsew", padx=(8, 0))
        ttk.Button(texts, text="Ver cómo se leen los ingredientes", command=self.show_ingredients).grid(row=2, column=0, sticky="w", pady=(4, 0))
        row += 1

        nutrition = ttk.LabelFrame(form, text="Nutrición (vacío = no se sabe)", padding=6)
        nutrition.grid(row=row, column=0, columnspan=4, sticky="ew", pady=6)
        for key, text in [("kcal", "kcal"), ("protein", "Prot. g"), ("carbohydrates", "Carb. g"), ("fat", "Grasa g")]:
            ttk.Label(nutrition, text=text).pack(side=tk.LEFT, padx=(0, 4))
            ttk.Entry(nutrition, textvariable=self.vars[key], width=6).pack(side=tk.LEFT, padx=(0, 10))
        for value, text in nr.NUTRITION_BASES.items():
            ttk.Radiobutton(nutrition, text=text, value=value, variable=self.vars["nutrition_basis"]).pack(side=tk.LEFT, padx=(4, 0))
        row += 1

        image = ttk.Frame(form)
        image.grid(row=row, column=0, columnspan=4, sticky="ew", pady=2)
        ttk.Label(image, text="Imagen", width=12).pack(side=tk.LEFT)
        ttk.Label(image, textvariable=self.vars["image_label"]).pack(side=tk.LEFT)
        ttk.Button(image, text="Quitar", command=self.clear_image).pack(side=tk.RIGHT)
        ttk.Button(image, text="Elegir imagen…", command=self.choose_image).pack(side=tk.RIGHT, padx=6)
        row += 1

        actions = ttk.Frame(form)
        actions.grid(row=row, column=0, columnspan=4, sticky="ew", pady=(10, 0))
        ttk.Label(actions, text="Ctrl+Enter estructura · Ctrl+S confirma", foreground="#666").pack(side=tk.LEFT)
        ttk.Button(actions, text="✔ Confirmar y guardar", command=self.save).pack(side=tk.RIGHT)
        ttk.Button(actions, text="Descartar", command=self.discard).pack(side=tk.RIGHT, padx=6)
        return form

    def _label(self, parent, text, row, column=0):
        ttk.Label(parent, text=text, width=12 if column == 0 else None).grid(
            row=row, column=column, sticky="w", padx=(0 if column == 0 else 12, 6), pady=2)

    def _text(self, parent, height=8, tab_moves_focus=True):
        """A multi-line box with a scrollbar (pasting several lines works). Returns the Text."""
        box = ttk.Frame(parent)
        text = tk.Text(box, height=height, width=24, wrap="word", undo=True, font=("Segoe UI", 10))
        scroll = ttk.Scrollbar(box, orient=tk.VERTICAL, command=text.yview)
        text.configure(yscrollcommand=scroll.set)
        scroll.pack(side=tk.RIGHT, fill=tk.Y)
        text.pack(fill=tk.BOTH, expand=True)
        if tab_moves_focus:
            text.bind("<Tab>", lambda e: (e.widget.tk_focusNext().focus(), "break")[1])
            text.bind("<Shift-Tab>", lambda e: (e.widget.tk_focusPrev().focus(), "break")[1])
        return text

    def _set_report(self, found: list[str], to_check: list[str], intro: str = ""):
        self.report.configure(state="normal")
        self.report.delete("1.0", tk.END)
        if intro:
            self.report.insert(tk.END, intro + "\n")
        for line in to_check:
            self.report.insert(tk.END, f"⚠ {line}\n", "check")
        for line in found:
            self.report.insert(tk.END, f"✔ {line}\n", "ok")
        self.report.configure(state="disabled")

    def report_text(self) -> str:
        return self.report.get("1.0", "end-1c")

    # ------------------------------------------------------------------ form values

    def get_form(self) -> dict:
        values = {key: var.get() for key, var in self.vars.items() if key != "image_label"}
        values["category"] = CATEGORY_BY_LABEL.get(values["category"], "")
        values["description"] = self.description.get("1.0", "end-1c")
        values["ingredients"] = self.ingredients.get("1.0", "end-1c")
        values["instructions"] = self.instructions.get("1.0", "end-1c")
        values["thermomix"] = self.thermomix.get()
        values["source_text"] = self.raw.get("1.0", "end-1c")
        return values

    def set_form(self, values: dict, include_raw: bool = True):
        for key, var in self.vars.items():
            if key != "image_label":
                var.set(values.get(key, ""))
        self.vars["category"].set(nr.CATEGORIES.get(values.get("category"), ""))
        self.vars["nutrition_basis"].set(values.get("nutrition_basis") or "perServing")
        boxes = [(self.description, "description"), (self.ingredients, "ingredients"), (self.instructions, "instructions")]
        if include_raw:
            boxes.append((self.raw, "source_text"))
        for box, key in boxes:
            box.delete("1.0", tk.END)
            box.insert("1.0", values.get(key, ""))
            box.edit_reset()
        self.thermomix.set(bool(values.get("thermomix")))

    def _review_fields(self) -> dict:
        """The form without the pasted text (what "Estructurar" fills in)."""
        values = self.get_form()
        values.pop("source_text")
        return values

    def _state(self):
        return self.get_form(), self.pending_image, self.remove_image

    def has_changes(self) -> bool:
        return self._state() != self.saved_state

    def _mark_saved(self):
        self.saved_state = self._state()

    def _update_image_label(self):
        if self.pending_image:
            text = f"Nueva: {Path(self.pending_image).name} (se copiará al guardar)"
        elif self.current and not self.remove_image and not self.current.get("imageIsPlaceholder", True):
            text = self.current["image"]
        else:
            text = "Sin imagen: se usará el placeholder"
        self.vars["image_label"].set(text)

    # ------------------------------------------------------------------ list

    def refresh_list(self, select_uuid: str | None = None):
        recipes, _ = self.library.load()
        query = nr.normalize(self.search.get())
        self._ignore_selection = True
        self.tree.delete(*self.tree.get_children())
        shown = 0
        for _, recipe in recipes:
            haystack = nr.normalize(" ".join([recipe.get("name", ""), *recipe.get("tags", []), recipe.get("sourcePlatform", "")]))
            if query and query not in haystack:
                continue
            shown += 1
            self.tree.insert("", tk.END, iid=recipe["uuid"], values=(
                f"{recipe['id']:04d}",
                recipe.get("name", ""),
                NUTRITION_LABELS[nr.nutrition_status(recipe)],
                "—" if recipe.get("imageIsPlaceholder", True) else "Sí",
            ))
        selected = select_uuid or (self.current or {}).get("uuid")
        if selected and self.tree.exists(selected):
            self.tree.selection_set(selected)
            self.tree.see(selected)
        self._ignore_selection = False
        total = len(recipes)
        self.count.set(f"{total} receta{'s' if total != 1 else ''}" + (f" · {shown} mostradas" if query else ""))

    def _on_select(self, _event):
        if self._ignore_selection:
            return
        selection = self.tree.selection()
        if not selection or (self.current and selection[0] == self.current["uuid"]):
            return
        if not self.confirm_discard():
            self.refresh_list()  # back to the recipe being edited
            return
        found = self.library.get(selection[0])
        if found:
            self.load(found[1])

    # ------------------------------------------------------------------ actions

    def confirm_discard(self) -> bool:
        if not self.has_changes():
            return True
        return messagebox.askyesno(APP_TITLE, "Hay cambios sin guardar en esta receta.\n\n¿Descartarlos?", icon="warning", default="no")

    def structure(self):
        """Reads the pasted text and fills in the review fields."""
        text = self.raw.get("1.0", "end-1c")
        if not text.strip():
            messagebox.showinfo(APP_TITLE, "Pega primero el texto de la receta.")
            return
        edited = self._review_fields()
        empty = not any(value for key, value in edited.items() if key != "nutrition_basis")
        if not empty and edited != self.structured_form and not messagebox.askyesno(
            APP_TITLE, "Has cambiado campos de la revisión.\n\n¿Reemplazarlos por lo que se lea del texto?",
            icon="warning", default="no",
        ):
            return
        parsed = parse_recipe_text(text)
        self.set_form(parsed.form, include_raw=False)
        self.structured_form = self._review_fields()
        self._set_report(parsed.found, parsed.to_check,
                         "Revisa los campos y corrige lo que haga falta. Si está bien: «Confirmar y guardar».")
        self.status.set("Texto estructurado: revisa y confirma.")

    def paste_and_structure(self):
        try:
            text = self.clipboard_get()
        except tk.TclError:
            messagebox.showinfo(APP_TITLE, "El portapapeles no contiene texto.")
            return
        if self.raw.get("1.0", "end-1c").strip() and not messagebox.askyesno(
            APP_TITLE, "¿Reemplazar el texto pegado por el del portapapeles?", default="yes"
        ):
            return
        self.raw.delete("1.0", tk.END)
        self.raw.insert("1.0", text)
        self.structure()

    def load(self, recipe: dict):
        self.current = recipe
        self.pending_image = None
        self.remove_image = False
        self.set_form(nr.recipe_to_form(recipe))
        self.structured_form = self._review_fields()
        self.heading.set(f"2. Revisar · receta {recipe['id']:04d}")
        self._set_report([], [], "Editando una receta guardada. Cambia lo que quieras y pulsa «Confirmar y guardar».")
        self._update_image_label()
        self._mark_saved()

    def new_recipe(self, ask=True):
        if ask and not self.confirm_discard():
            return
        self.current = None
        self.pending_image = None
        self.remove_image = False
        self.set_form({"nutrition_basis": "perServing"})
        self.structured_form = None
        self.heading.set("2. Revisar y confirmar")
        self._set_report([], [], START_HINT)
        self._update_image_label()
        self._mark_saved()
        self._ignore_selection = True
        self.tree.selection_remove(*self.tree.selection())
        self._ignore_selection = False
        self.raw.focus_set()

    def discard(self):
        if self.has_changes() and self.confirm_discard():
            found = self.library.get(self.current["uuid"]) if self.current else None
            if found:
                self.load(found[1])
            else:
                self.new_recipe(ask=False)

    def save(self):
        try:
            recipe, warnings = nr.build_recipe(self.get_form(), self.current)
        except nr.RecipeError as error:
            messagebox.showerror(APP_TITLE, str(error))
            return
        if warnings and not messagebox.askyesno(
            APP_TITLE, "Revisa antes de guardar:\n\n" + "\n".join(f"• {w}" for w in warnings) + "\n\n¿Guardar de todos modos?",
            icon="warning", default="no",
        ):
            return
        duplicates = self.library.find_duplicates(recipe)
        if duplicates and not messagebox.askyesno(
            APP_TITLE,
            "Puede que esta receta ya exista:\n\n"
            + "\n".join(f"• {d['id']:04d} {d['name']} ({why})" for d, why in duplicates)
            + "\n\n¿Guardar de todos modos?",
            icon="warning", default="no",
        ):
            return
        try:
            saved = self.library.save(recipe, image=self.pending_image, remove_image=self.remove_image)
        except (nr.RecipeError, OSError) as error:
            messagebox.showerror(APP_TITLE, f"No se ha guardado.\n\n{error}")
            return
        message = f"Guardada: {saved['id']:04d} {saved['name']}"
        if self.current is None:
            self.new_recipe(ask=False)  # ready for the next recipe
            self.refresh_list()
            self._set_report([], [], f"✔ {message}.\n{START_HINT}")
        else:
            self.load(saved)
            self.refresh_list(select_uuid=saved["uuid"])
        self.status.set(f"{message} · Carpeta: {self.library.root}")

    def delete(self):
        if not self.current:
            messagebox.showinfo(APP_TITLE, "Selecciona en la lista la receta que quieres eliminar.")
            return
        name = f"{self.current['id']:04d} {self.current['name']}"
        if not messagebox.askyesno(
            APP_TITLE, f"¿Eliminar «{name}»?\n\nSe borrarán su archivo JSON y su imagen. No se puede deshacer.",
            icon="warning", default="no",
        ):
            return
        try:
            self.library.delete(self.current["uuid"])
        except (nr.RecipeError, OSError) as error:
            messagebox.showerror(APP_TITLE, f"No se ha eliminado.\n\n{error}")
            return
        self.new_recipe(ask=False)
        self.refresh_list()
        self.status.set(f"Eliminada: {name}")

    def choose_image(self):
        path = filedialog.askopenfilename(
            title="Elegir imagen de la receta",
            filetypes=[("Imágenes", "*.jpg *.jpeg *.png *.webp *.heic"), ("Todos los archivos", "*.*")],
        )
        if path:
            if Path(path).suffix.lower() not in nr.IMAGE_EXTENSIONS:
                messagebox.showerror(APP_TITLE, "Usa una imagen JPG, PNG, WEBP o HEIC.")
                return
            self.pending_image = path
            self.remove_image = False
            self._update_image_label()

    def clear_image(self):
        self.pending_image = None
        self.remove_image = bool(self.current and not self.current.get("imageIsPlaceholder", True))
        self._update_image_label()

    def show_ingredients(self):
        items = nr.parse_ingredients(self.ingredients.get("1.0", "end-1c"))
        window = tk.Toplevel(self)
        window.title("Ingredientes interpretados")
        window.geometry("560x360")
        ttk.Label(window, text="Así los leerá NutriFit. Si una cantidad o unidad no es correcta, corrige la línea.", padding=8).pack(anchor="w")
        tree = ttk.Treeview(window, columns=("quantity", "unit", "name"), show="headings")
        for column, title, width in [("quantity", "Cantidad", 80), ("unit", "Unidad", 80), ("name", "Ingrediente", 360)]:
            tree.heading(column, text=title)
            tree.column(column, width=width, anchor="w")
        for item in items:
            tree.insert("", tk.END, values=(nr.format_quantity(item["quantity"]), item["unit"] or "", item["name"]))
        tree.pack(fill=tk.BOTH, expand=True, padx=8)
        ttk.Button(window, text="Cerrar", command=window.destroy).pack(pady=8)

    def open_folder(self):
        os.startfile(self.library.root)  # Windows

    def close(self):
        if self.confirm_discard():
            self.destroy()

    def report_callback_exception(self, exc, value, tb):
        # pythonw has no console: show unexpected errors instead of hiding them.
        messagebox.showerror(APP_TITLE, "Error inesperado:\n\n" + "".join(traceback.format_exception(exc, value, tb))[-2000:])


def main():
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent / DEFAULT_FOLDER_NAME
    try:
        app = RecipeBuilder(folder)
    except Exception as error:  # e.g. the folder cannot be created
        messagebox.showerror(APP_TITLE, f"No se puede abrir la carpeta de recetas:\n{folder}\n\n{error}")
        return
    app.mainloop()


if __name__ == "__main__":
    main()
