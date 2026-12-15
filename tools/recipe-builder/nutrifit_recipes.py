"""Logic of the NutriFit Recipe Builder: no user interface, standard library only.

A recipe library is a folder with this layout (the NutriFit app imports it):

    NutriFit Recipes/
        index.json                      general index (rebuilt after every change)
        recipes/0001-pollo-al-curry.json one JSON file per recipe
        images/0001-pollo-al-curry.jpg   the recipe's image, named after the recipe
        images/placeholder.png           used by recipes without an image

The format is described in FORMAT.md. Nothing here invents data: empty fields
stay empty (null) in the JSON.
"""

from __future__ import annotations

import json
import math
import os
import re
import shutil
import struct
import tempfile
import unicodedata
import uuid
import zlib
from datetime import datetime, timezone
from pathlib import Path

FORMAT = "nutrifit-recipe"
INDEX_FORMAT = "nutrifit-recipe-index"
FORMAT_VERSION = 1

RECIPES_DIR = "recipes"
IMAGES_DIR = "images"
INDEX_FILE = "index.json"
PLACEHOLDER_IMAGE = f"{IMAGES_DIR}/placeholder.png"

# Limits shared with the app (RecipeRules / RecipeDraft in NutriFitCore).
MAX_NAME_LENGTH = 150
SERVINGS_RANGE = (1, 100)
MINUTES_RANGE = (0, 1440)

# Stored value -> label shown in the form. The values are the app's meal tags.
CATEGORIES = {
    "breakfast": "Desayuno",
    "lunch": "Comida",
    "snack": "Merienda",
    "dinner": "Cena",
}
PLATFORMS = ["Cookidoo", "Web", "Instagram", "TikTok", "YouTube", "Facebook", "Pinterest", "Libro", "Otra"]
NUTRITION_BASES = {"perServing": "Por ración", "wholeRecipe": "Receta completa"}
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".heic"}
NUTRIENT_FIELDS = [
    ("kcal", "Calorías"),
    ("protein", "Proteínas"),
    ("carbohydrates", "Carbohidratos"),
    ("fat", "Grasas"),
]


class RecipeError(ValueError):
    """A value the user entered is not valid. The message is shown as is."""


# ---------------------------------------------------------------------------
# Text helpers


def normalize(text: str) -> str:
    """Case-, accent- and whitespace-insensitive key (like Validation.comparisonKey)."""
    decomposed = unicodedata.normalize("NFKD", text or "")
    without_marks = "".join(c for c in decomposed if not unicodedata.combining(c))
    return " ".join(without_marks.casefold().split())


def slugify(text: str, max_length: int = 50) -> str:
    """'Pollo al curry (Thermomix)' -> 'pollo-al-curry-thermomix'."""
    ascii_text = normalize(text).encode("ascii", "ignore").decode("ascii")
    slug = re.sub(r"[^a-z0-9]+", "-", ascii_text).strip("-")
    return slug[:max_length].rstrip("-") or "receta"


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# ---------------------------------------------------------------------------
# Ingredients: same rules as IngredientLineParser in the app, so a line is
# understood the same way here and on the iPhone.

_UNIT_GROUPS = {
    "g": ["g", "gr", "grs", "gram", "grams", "gramo", "gramos"],
    "kg": ["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms", "kilogramo", "kilogramos"],
    "mg": ["mg"],
    "ml": ["ml", "milliliter", "milliliters", "millilitre", "millilitres", "mililitro", "mililitros"],
    "cl": ["cl"],
    "dl": ["dl"],
    "l": ["l", "liter", "liters", "litre", "litres", "litro", "litros"],
    "tsp": ["tsp", "teaspoon", "teaspoons", "cucharadita", "cucharaditas", "cdta", "cdtas", "cdita", "cditas"],
    "tbsp": ["tbsp", "tablespoon", "tablespoons", "cucharada", "cucharadas", "cda", "cdas"],
    "cup": ["cup", "cups", "taza", "tazas"],
    "pinch": ["pinch", "pinches", "pizca", "pizcas"],
    "clove": ["clove", "cloves", "diente", "dientes"],
    "slice": ["slice", "slices", "rebanada", "rebanadas", "loncha", "lonchas"],
    "can": ["can", "cans", "lata", "latas"],
    "piece": ["piece", "pieces", "pc", "pcs", "unit", "units", "unidad", "unidades", "ud", "uds"],
    "serving": ["serving", "servings", "racion", "raciones"],
}
UNIT_ALIASES = {spelling: canonical for canonical, spellings in _UNIT_GROUPS.items() for spelling in spellings}
_VULGAR_FRACTIONS = {"½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1 / 3, "⅔": 2 / 3, "⅛": 0.125}
_CONNECTORS = {"of", "de"}
_BULLETS = "-•*·"
_NUMBER_CHARS = set("0123456789.,")


def parse_number(token: str) -> float | None:
    """A positive number: 200, 1.5, 1,5, 1/2, ½ or 1½."""
    if not token:
        return None
    if token[-1] in _VULGAR_FRACTIONS:
        whole = token[:-1]
        if not whole:
            return _VULGAR_FRACTIONS[token[-1]]
        if not re.fullmatch(r"[0-9]+", whole):
            return None
        return int(whole) + _VULGAR_FRACTIONS[token[-1]]
    if "/" in token:
        parts = token.split("/")
        if len(parts) != 2 or not all(re.fullmatch(r"[0-9]+", p) for p in parts):
            return None
        numerator, denominator = int(parts[0]), int(parts[1])
        if numerator <= 0 or denominator <= 0:
            return None
        return numerator / denominator
    if not all(c in _NUMBER_CHARS for c in token) or not token[0].isdigit():
        return None
    try:
        value = float(token.replace(",", "."))
    except ValueError:
        return None
    return value if math.isfinite(value) and value > 0 else None


def _number_with_attached_unit(token: str) -> tuple[float, str] | None:
    """'200g' or '1.5kg'."""
    split = next((i for i, c in enumerate(token) if c not in _NUMBER_CHARS), None)
    if not split:  # None (only digits) or 0 (starts with a letter)
        return None
    value = parse_number(token[:split])
    unit = UNIT_ALIASES.get(normalize(token[split:]))
    if value is None or unit is None:
        return None
    return value, unit


def parse_ingredient_line(raw: str) -> dict | None:
    """'200 g de pollo' -> {'quantity': 200, 'unit': 'g', 'name': 'pollo'}; None if empty.

    Only a leading quantity and a known unit are interpreted; the rest is the
    name, so nothing written is lost.
    """
    line = raw.strip()
    while line and line[0] in _BULLETS:
        line = line[1:].strip()
    if not line:
        return None

    tokens = line.split()
    quantity = None
    unit = None
    value = parse_number(tokens[0])
    if value is not None:
        quantity = value
        tokens.pop(0)
        if tokens and ("/" in tokens[0] or len(tokens[0]) == 1):
            fraction = parse_number(tokens[0])
            if fraction is not None and fraction < 1:
                quantity += fraction
                tokens.pop(0)
    else:
        attached = _number_with_attached_unit(tokens[0])
        if attached:
            quantity, unit = attached
            tokens.pop(0)

    if quantity is not None and unit is None and len(tokens) > 1 and normalize(tokens[0]) in UNIT_ALIASES:
        unit = UNIT_ALIASES[normalize(tokens.pop(0))]
    if unit is not None and len(tokens) > 1 and normalize(tokens[0]) in _CONNECTORS:
        tokens.pop(0)

    name = " ".join(tokens)
    if not name:
        # Only a number: keep the whole line as the name rather than lose it.
        return {"quantity": None, "unit": None, "name": line}
    return {"quantity": _clean_number(quantity), "unit": unit, "name": name}


def parse_ingredients(text: str) -> list[dict]:
    """One ingredient per non-empty line, each with its original text."""
    result = []
    for raw in (text or "").splitlines():
        parsed = parse_ingredient_line(raw)
        if parsed:
            result.append({"text": raw.strip(), **parsed})
    return result


def format_quantity(quantity: float | None) -> str:
    """200, 1.5, 1/3 or 1 2/3 (like IngredientLineParser.format)."""
    if quantity is None:
        return ""
    if quantity == int(quantity):
        return str(int(quantity))
    thirds = quantity * 3
    if abs(thirds - round(thirds)) < 1e-9:
        whole = int(quantity)
        fraction = f"{round(thirds) - whole * 3}/3"
        return fraction if whole == 0 else f"{whole} {fraction}"
    return f"{quantity:.3f}".rstrip("0").rstrip(".")


def _clean_number(value: float | None) -> float | int | None:
    """Whole numbers are written without decimals in the JSON."""
    if value is None:
        return None
    return int(value) if value == int(value) else value


# ---------------------------------------------------------------------------
# Form -> recipe


def _optional_int(text: str, label: str, low: int, high: int) -> int | None:
    text = (text or "").strip()
    if not text:
        return None
    if not re.fullmatch(r"[0-9]+", text):
        raise RecipeError(f"{label}: escribe un número entero (por ejemplo 15).")
    value = int(text)
    if not low <= value <= high:
        raise RecipeError(f"{label}: usa un número entre {low} y {high}.")
    return value


def _optional_amount(text: str, label: str) -> float | int | None:
    text = (text or "").strip()
    if not text:
        return None
    if not re.fullmatch(r"[0-9]+([.,][0-9]+)?", text):
        raise RecipeError(f"{label}: escribe un número de 0 o más (por ejemplo 12,5) o déjalo vacío.")
    return _clean_number(float(text.replace(",", ".")))


def _tags(text: str) -> list[str]:
    tags, seen = [], set()
    for part in (text or "").split(","):
        tag = " ".join(part.split())
        if tag and normalize(tag) not in seen:
            seen.add(normalize(tag))
            tags.append(tag)
    return tags


def nutrition_status(recipe: dict) -> str:
    """'complete', 'partial' or 'none'."""
    nutrition = recipe.get("nutrition") or {}
    known = [nutrition.get(key) is not None for key, _ in NUTRIENT_FIELDS]
    if all(known):
        return "complete"
    return "partial" if any(known) else "none"


def build_recipe(form: dict, previous: dict | None = None) -> tuple[dict, list[str]]:
    """Validates the form values and returns (recipe, warnings).

    `form` holds the raw text of each field (see RecipeForm in the GUI).
    Errors raise RecipeError; warnings are things the user may want to fix but
    that do not prevent saving. `previous` is the recipe being edited: its id,
    uuid, image and creation date are kept.
    """
    name = " ".join((form.get("name") or "").split())
    if not name:
        raise RecipeError("Nombre: es obligatorio.")
    if len(name) > MAX_NAME_LENGTH:
        raise RecipeError(f"Nombre: usa como máximo {MAX_NAME_LENGTH} caracteres.")

    category = form.get("category") or None
    if category is not None and category not in CATEGORIES:
        raise RecipeError("Categoría: elige una de la lista.")

    url = (form.get("source_url") or "").strip()
    if url and not re.fullmatch(r"https?://\S+", url):
        raise RecipeError("URL: debe empezar por http:// o https:// y no tener espacios.")

    servings_text = (form.get("servings") or "").strip()
    if not servings_text:
        raise RecipeError("Raciones: es obligatorio (mira cuántas raciones indica la receta original).")
    servings = _optional_int(servings_text, "Raciones", *SERVINGS_RANGE)

    prep = _optional_int(form.get("prep_minutes"), "Tiempo de preparación", *MINUTES_RANGE)
    cook = _optional_int(form.get("cook_minutes"), "Tiempo de cocción", *MINUTES_RANGE)
    total = _optional_int(form.get("total_minutes"), "Tiempo total", *MINUTES_RANGE)
    if (prep or 0) + (cook or 0) > MINUTES_RANGE[1]:
        raise RecipeError("Tiempos: preparación y cocción juntos no pueden pasar de 1440 minutos (24 h).")

    nutrition = {"basis": form.get("nutrition_basis") or "perServing"}
    if nutrition["basis"] not in NUTRITION_BASES:
        raise RecipeError("Nutrición: indica si los valores son por ración o de la receta completa.")
    for key, label in NUTRIENT_FIELDS:
        nutrition[key] = _optional_amount(form.get(key), label)

    ingredients = parse_ingredients(form.get("ingredients"))
    instructions = [line.strip() for line in (form.get("instructions") or "").splitlines() if line.strip()]

    warnings = []
    if not ingredients:
        warnings.append("No hay ingredientes.")
    if not instructions:
        warnings.append("No hay instrucciones.")
    status = nutrition_status({"nutrition": nutrition})
    if status == "partial":
        warnings.append(
            "La nutrición está incompleta: la app solo la usará en los cálculos si tiene los cuatro valores "
            "(los conocidos se guardan en las notas de la receta)."
        )
    if nutrition["kcal"] is not None and nutrition["kcal"] > 5000:
        warnings.append(f"{nutrition['kcal']} kcal parece mucho: comprueba que no sobra ningún cero.")

    previous = previous or {}
    recipe = {
        "format": FORMAT,
        "formatVersion": FORMAT_VERSION,
        "id": previous.get("id"),
        "uuid": previous.get("uuid"),
        "name": name,
        "description": (form.get("description") or "").strip(),
        "category": category,
        "tags": _tags(form.get("tags")),
        "sourceUrl": url,
        "sourcePlatform": " ".join((form.get("source_platform") or "").split()),
        "servings": servings,
        "prepMinutes": prep,
        "cookMinutes": cook,
        "totalMinutes": total,
        "ingredients": ingredients,
        "instructions": instructions,
        "nutrition": nutrition,
        "thermomix": bool(form.get("thermomix")),
        "image": previous.get("image", PLACEHOLDER_IMAGE),
        "imageIsPlaceholder": previous.get("imageIsPlaceholder", True),
        "createdAt": previous.get("createdAt"),
        "updatedAt": previous.get("updatedAt"),
        "sourceText": (form.get("source_text") or "").strip(),
    }
    return recipe, warnings


def recipe_to_form(recipe: dict) -> dict:
    """The form values that produce `recipe` again (for editing)."""
    nutrition = recipe.get("nutrition") or {}

    def number(value):
        return "" if value is None else str(value).replace(".", ",")

    form = {
        "name": recipe.get("name", ""),
        "description": recipe.get("description", ""),
        "category": recipe.get("category") or "",
        "tags": ", ".join(recipe.get("tags") or []),
        "source_url": recipe.get("sourceUrl", ""),
        "source_platform": recipe.get("sourcePlatform", ""),
        "servings": number(recipe.get("servings")),
        "prep_minutes": number(recipe.get("prepMinutes")),
        "cook_minutes": number(recipe.get("cookMinutes")),
        "total_minutes": number(recipe.get("totalMinutes")),
        "ingredients": "\n".join(i.get("text") or i.get("name", "") for i in recipe.get("ingredients") or []),
        "instructions": "\n".join(recipe.get("instructions") or []),
        "nutrition_basis": nutrition.get("basis") or "perServing",
        "thermomix": bool(recipe.get("thermomix")),
        "source_text": recipe.get("sourceText", ""),
    }
    for key, _ in NUTRIENT_FIELDS:
        form[key] = number(nutrition.get(key))
    return form


# ---------------------------------------------------------------------------
# Library folder


def _write_json_atomically(path: Path, data: dict) -> None:
    """Writes to a temporary file first so a crash never leaves a half-written file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=".tmp-", suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as file:
            json.dump(data, file, ensure_ascii=False, indent=2)
            file.write("\n")
        os.replace(temp, path)
    except BaseException:
        if os.path.exists(temp):
            os.remove(temp)
        raise


def _placeholder_png(width: int = 600, height: int = 400) -> bytes:
    """A plain light-grey PNG, built with the standard library."""
    row = b"\x00" + bytes((229, 231, 235)) * width
    raw = row * height

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


class Library:
    """The recipe folder. Every method reads the files again, so the folder on
    disk is always the source of truth (the index is rebuilt from it)."""

    def __init__(self, root: str | Path):
        self.root = Path(root)
        self.recipes_dir = self.root / RECIPES_DIR
        self.images_dir = self.root / IMAGES_DIR
        self.index_path = self.root / INDEX_FILE

    def ensure_structure(self) -> None:
        self.recipes_dir.mkdir(parents=True, exist_ok=True)
        self.images_dir.mkdir(parents=True, exist_ok=True)
        placeholder = self.root / PLACEHOLDER_IMAGE
        if not placeholder.exists():
            placeholder.write_bytes(_placeholder_png())
        if not self.index_path.exists():
            self.write_index()

    # Reading

    def load(self) -> tuple[list[tuple[Path, dict]], list[str]]:
        """All recipes (file, recipe) sorted by id, and the files that could not be read."""
        recipes, problems = [], []
        if not self.recipes_dir.exists():
            return recipes, problems
        for path in sorted(self.recipes_dir.glob("*.json")):
            try:
                recipe = json.loads(path.read_text(encoding="utf-8"))
                if recipe.get("format") != FORMAT or not recipe.get("uuid") or not isinstance(recipe.get("id"), int):
                    raise ValueError("no es una receta de NutriFit")
                recipes.append((path, recipe))
            except (OSError, ValueError, AttributeError) as error:
                problems.append(f"{RECIPES_DIR}/{path.name}: {error}")
        recipes.sort(key=lambda item: item[1]["id"])
        return recipes, problems

    def get(self, recipe_uuid: str) -> tuple[Path, dict] | None:
        recipes, _ = self.load()
        return next(((p, r) for p, r in recipes if r["uuid"] == recipe_uuid), None)

    def next_id(self) -> int:
        """IDs are never reused, even after a deletion (the index remembers the next one)."""
        recipes, _ = self.load()
        highest = max((r["id"] for _, r in recipes), default=0)
        stored = 1
        try:
            stored = int(json.loads(self.index_path.read_text(encoding="utf-8")).get("nextId", 1))
        except (OSError, ValueError, TypeError, AttributeError):
            pass
        return max(highest + 1, stored, 1)

    def find_duplicates(self, recipe: dict) -> list[tuple[dict, str]]:
        """Other recipes with the same name (ignoring case and accents) or the same URL."""
        name = normalize(recipe.get("name", ""))
        url = normalize(recipe.get("sourceUrl", "")).rstrip("/")
        found = []
        for _, other in self.load()[0]:
            if other["uuid"] == recipe.get("uuid"):
                continue
            if name and normalize(other.get("name", "")) == name:
                found.append((other, "mismo nombre"))
            elif url and normalize(other.get("sourceUrl", "")).rstrip("/") == url:
                found.append((other, "misma URL"))
        return found

    # Writing

    def save(self, recipe: dict, image: str | None = None, remove_image: bool = False) -> dict:
        """Writes the recipe (new or edited) and returns what was saved.

        - image: path of a picture on the computer; it is copied to images/ with
          the recipe's file name.
        - remove_image: go back to the placeholder.
        Renaming a recipe renames its JSON and its image.
        """
        self.ensure_structure()
        recipe = dict(recipe)
        existing = self.get(recipe["uuid"]) if recipe.get("uuid") else None
        old_path, old = existing if existing else (None, {})

        if existing:
            recipe["id"], recipe["uuid"], recipe["createdAt"] = old["id"], old["uuid"], old.get("createdAt")
        else:
            recipe["id"] = self.next_id()
            recipe["uuid"] = str(uuid.uuid4()).upper()
            recipe["createdAt"] = now_iso()
        recipe["updatedAt"] = now_iso()
        stem = f"{recipe['id']:04d}-{slugify(recipe['name'])}"

        old_image = None if old.get("imageIsPlaceholder", True) else old.get("image")
        new_image = old_image
        if image:
            source = Path(image)
            extension = source.suffix.lower()
            if extension not in IMAGE_EXTENSIONS:
                raise RecipeError("Imagen: usa un archivo JPG, PNG, WEBP o HEIC.")
            if not source.is_file():
                raise RecipeError(f"Imagen: no se encuentra el archivo {source}.")
            extension = ".jpg" if extension == ".jpeg" else extension
            new_image = f"{IMAGES_DIR}/{stem}{extension}"
            destination = self.root / new_image
            if not (destination.exists() and os.path.samefile(source, destination)):
                fd, temp = tempfile.mkstemp(dir=self.images_dir, prefix=".tmp-")
                os.close(fd)
                try:
                    shutil.copyfile(source, temp)
                    os.replace(temp, destination)
                except BaseException:
                    if os.path.exists(temp):
                        os.remove(temp)
                    raise
        elif remove_image:
            new_image = None
        elif old_image:
            # Same picture; renamed if the recipe was renamed.
            new_image = f"{IMAGES_DIR}/{stem}{Path(old_image).suffix}"
            if new_image != old_image and (self.root / old_image).exists():
                os.replace(self.root / old_image, self.root / new_image)

        recipe["image"] = new_image or PLACEHOLDER_IMAGE
        recipe["imageIsPlaceholder"] = new_image is None

        new_path = self.recipes_dir / f"{stem}.json"
        _write_json_atomically(new_path, recipe)
        if old_path and old_path != new_path and old_path.exists():
            old_path.unlink()
        if old_image and old_image != new_image:
            self._remove_image(old_image)
        self.write_index()
        return recipe

    def delete(self, recipe_uuid: str) -> dict:
        """Deletes the recipe's JSON and its own image (never the placeholder)."""
        existing = self.get(recipe_uuid)
        if not existing:
            raise RecipeError("La receta ya no existe.")
        path, recipe = existing
        next_id = self.next_id()
        path.unlink()
        if not recipe.get("imageIsPlaceholder", True) and recipe.get("image"):
            self._remove_image(recipe["image"])
        self.write_index(next_id=next_id)
        return recipe

    def _remove_image(self, relative: str) -> None:
        path = (self.root / relative).resolve()
        if relative != PLACEHOLDER_IMAGE and path.parent == self.images_dir.resolve() and path.exists():
            path.unlink()

    def write_index(self, next_id: int | None = None) -> dict:
        recipes, problems = self.load()
        index = {
            "format": INDEX_FORMAT,
            "formatVersion": FORMAT_VERSION,
            "updatedAt": now_iso(),
            "nextId": max(next_id or 0, self.next_id()),
            "count": len(recipes),
            "recipes": [
                {
                    "id": r["id"],
                    "uuid": r["uuid"],
                    "name": r.get("name", ""),
                    "category": r.get("category"),
                    "tags": r.get("tags") or [],
                    "servings": r.get("servings"),
                    "thermomix": bool(r.get("thermomix")),
                    "nutrition": nutrition_status(r),
                    "sourcePlatform": r.get("sourcePlatform", ""),
                    "file": f"{RECIPES_DIR}/{path.name}",
                    "image": r.get("image"),
                    "imageIsPlaceholder": r.get("imageIsPlaceholder", True),
                    "updatedAt": r.get("updatedAt"),
                }
                for path, r in recipes
            ],
            "unreadableFiles": problems,
        }
        _write_json_atomically(self.index_path, index)
        return index
