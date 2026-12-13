"""Turns the raw text of a recipe (pasted from Cookidoo, a web page, an Instagram
or TikTok caption, a message...) into the values of the review form.

It only reads what is written: anything it cannot find stays empty and is
reported, so the user completes it before confirming. Standard library only.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from nutrifit_recipes import CATEGORIES, UNIT_ALIASES, normalize, parse_ingredient_line, parse_number

INGREDIENT_HEADINGS = [
    "lista de ingredientes", "ingredientes", "ingredients", "ingredient list", "que necesitas", "necesitas",
    "lo que necesitas", "necesitaras", "full recipe", "what you need", "what you'll need", "what you’ll need",
    "what you will need", "you will need", "you'll need", "you’ll need",
]
STEP_HEADINGS = [
    "modo de preparacion", "instrucciones", "instructions", "directions", "method", "preparation",
    "steps", "preparacion", "elaboracion", "pasos", "procedimiento", "como se hace", "como hacerlo",
    "como hacerla", "como prepararlo", "como prepararla", "paso a paso", "metodo", "how to make it", "how to make",
    "how to cook it", "how to cook", "how to prepare", "step by step", "cooking instructions",
]
NUTRITION_HEADINGS = [
    "informacion nutricional", "valores nutricionales", "valor nutricional", "nutrition facts",
    "nutrition information", "nutrition", "nutricion", "macros",
]
# Page text that is not part of the recipe (Cookidoo, blogs).
IGNORED_LINES = {
    "dificultad", "facil", "media", "medio", "dificil", "imprimir", "compartir", "guardar",
    "ver mas", "ver receta", "favoritos", "anadir a favoritos", "difficulty", "easy", "medium", "print", "share",
}

# "Ingredients (1 bowl)": a bowl, plate or portion is one serving.
BOWL_WORDS = ["bowls", "bowl", "boles", "bol", "cuencos", "cuenco", "platos", "plato", "plates", "plate", "portions", "portion"]
SERVING_WORDS = (r"(?:raciones|racion|porciones|porcion|personas|persona|comensales|servings|serving|people|pax|"
                 + "|".join(BOWL_WORDS) + ")")
SERVING_LABELS = r"(?:raciones|porciones|comensales|servings|serves|rinde|yield|makes)"
PREP_LABELS = ["tiempo de preparacion", "tiempo de elaboracion", "tiempo activo", "preparation time", "prep time",
               "active time", "preparacion", "elaboracion", "prep"]
COOK_LABELS = ["tiempo de coccion", "tiempo de horno", "cooking time", "cook time", "coccion", "horno", "cocinado", "cook"]
TOTAL_LABELS = ["tiempo total", "total time", "listo en", "ready in", "done in", "made in", "hecho en", "takes",
                "duracion", "total", "tiempo"]
# Words allowed next to an unlabelled time: "aprox. 45 min" is the recipe's time,
# "Cocina 40 minutos" is a step.
TIME_FILLER = {"aprox", "aproximadamente", "unos", "unas", "en", "listo", "ready", "in", "about", "approx", "approximately"}
DURATION_UNITS = r"(?:h|hr|hrs|hora|horas|hour|hours|min|mins|minuto|minutos|minute|minutes|m)"

NUMBER = r"(\d+(?:[.,]\d+)?)"
APPROX = r"(?:[~≈±]\s*|(?:approx|aprox|aproximadamente|about|around|unos|unas)\.?\s*)?"
NUTRIENT_LABELS = {
    "protein": r"(?:proteinas|proteina|proteins|protein|prot)",
    "carbohydrates": r"(?:hidratos de carbono|carbohidratos|carbohidrato|hidratos|carbohydrates|carbohydrate|carbs)",
    "fat": r"(?:grasas totales|grasas|grasa|lipidos|fats|fat)",
}
ENERGY_LABEL = r"(?:calorias|caloria|calories|calorie|energia|energy|kcal)"
NUTRIENT_START = re.compile("(?:" + "|".join([ENERGY_LABEL, *NUTRIENT_LABELS.values()]) + r")\b")

# A line that is only one of these labels takes its value from the next line
# ("Raciones" / "4 raciones", "Proteína" / "31 g" in Cookidoo).
VALUE_LABELS = {
    "raciones", "porciones", "comensales", "servings", "serves", "rinde", "yield", "personas",
    "tiempo de preparacion", "tiempo de elaboracion", "tiempo activo", "preparation time", "prep time",
    "active time", "tiempo de coccion", "tiempo de horno", "cooking time", "cook time", "coccion",
    "tiempo total", "total time", "tiempo",
    "calorias", "calories", "energia", "energy", "kcal", "proteinas", "proteina", "protein",
    "hidratos de carbono", "carbohidratos", "hidratos", "carbohydrates", "carbs", "grasas", "grasa", "fat",
    "grasas totales", "lipidos",
}

MEAL_WORDS = {
    "desayuno": "breakfast", "breakfast": "breakfast",
    "comida": "lunch", "almuerzo": "lunch", "lunch": "lunch",
    "merienda": "snack", "snack": "snack",
    "cena": "dinner", "dinner": "dinner",
}
PLATFORM_DOMAINS = [
    ("cookidoo", "Cookidoo"), ("instagram", "Instagram"), ("tiktok", "TikTok"), ("youtube", "YouTube"),
    ("youtu.be", "YouTube"), ("facebook", "Facebook"), ("fb.watch", "Facebook"), ("pinterest", "Pinterest"),
    ("pin.it", "Pinterest"),
]
THERMOMIX_PATTERN = re.compile(r"thermomix|\btm ?(?:5|6|7|31)\b|varoma|\bvel(?:\.|ocidad)? ?\d|giro inverso|cookidoo")


@dataclass
class ParsedText:
    """Form values (as text, like the form fields) and what the user should check."""

    form: dict
    found: list[str] = field(default_factory=list)
    to_check: list[str] = field(default_factory=list)


# ---------------------------------------------------------------------------
# Line helpers


def _clean(line: str) -> str:
    """Without bullets and Markdown marks: '## Ingredientes', '**Pasos**', '- 2 huevos'."""
    line = re.sub(r"^#+\s+", "", line.strip())  # a heading, not a hashtag ('#vegano')
    line = re.sub(r"^[-•*·▪►✓✔]+\s*", "", line)
    return line.strip("*_ \t")


def _heading(key: str, headings: list[str], allow_digits: bool, max_length: int = 45) -> bool:
    key = key.rstrip(":").strip()
    if not allow_digits and re.search(r"\d", key):
        return False  # "Preparación: 15 min" is a time, not the steps heading
    return any(key == h or ((key.startswith(h + " ") or key.startswith(h + ":")) and len(key) <= max_length)
               for h in headings)


def _nutrition_heading(key: str) -> bool:
    """'Macros per serving (half the nuggets + half the dip):' may be long."""
    return _heading(key, NUTRITION_HEADINGS, True, max_length=45) or (
        key.rstrip().endswith(":") and _heading(key, NUTRITION_HEADINGS, True, max_length=90)
    )


def _section_heading(line: str, following: list[str]) -> bool:
    """A named ingredient section: 'NUGGETS (makes about 23, serves 2):', 'PARA LA MASA:',
    'High-protein ranch dip:' followed by lines that start with a quantity."""
    stripped = line.strip()
    letters = [c for c in stripped if c.isalpha()]
    shouty = bool(letters) and all(c.isupper() for c in letters) and len(stripped) <= 50
    if not (stripped.endswith(":") or shouty) or len(stripped) > 80 or _is_description(stripped):
        return False
    return sum(1 for next_line in following[:3] if _starts_with_quantity(next_line)) >= 2


def _quantity_only(line: str) -> bool:
    """'400 g', '400g' or '2': the ingredient's name is on the next line."""
    tokens = line.split()
    if len(tokens) == 1:
        attached = re.fullmatch(r"([\d.,/½¼¾⅓⅔⅛]+)([a-zA-Z]+)\.?", tokens[0])
        return parse_number(tokens[0]) is not None or bool(
            attached and parse_number(attached.group(1)) and normalize(attached.group(2)) in UNIT_ALIASES
        )
    return len(tokens) == 2 and parse_number(tokens[0]) is not None and normalize(tokens[1].rstrip(".")) in UNIT_ALIASES


_FRACTION_CHARS = "½¼¾⅓⅔⅛"
_METRIC = re.compile(r"^[\d.,]+\s*(?:g|gr|kg|mg|ml|l)\b", re.IGNORECASE)


def _quantity_first(line: str) -> str:
    """'Greek yogurt — ⅓ cup / 60g' -> '60g Greek yogurt (⅓ cup)'; 'Harina: 200 g' ->
    '200 g Harina'. Grams or millilitres are preferred when several amounts are
    given; the others are kept in brackets. Other lines are returned unchanged."""
    match = re.match(
        r"(?P<name>[^\d" + _FRACTION_CHARS + r"].*?)(?:\s+[—–-]\s+|:\s+)(?P<amount>[~≈]?\s*[\d" + _FRACTION_CHARS + r"].*)$",
        line,
    )
    key = normalize(line)
    if not match or _nutrition(key) or _servings(key) or _times(key):
        return line
    name = match["name"].strip()
    amount = match["amount"].lstrip("~≈ ").strip()
    alternatives = [a.strip() for a in re.split(r"\s+/\s+|(?<=[a-zA-Z])/(?=\s*\d)", amount) if a.strip()]
    chosen = next((a for a in alternatives if _METRIC.match(a)), alternatives[0])
    extras = [a for a in alternatives if a != chosen]
    lead = re.match(r"([\d.,/" + _FRACTION_CHARS + r"]+(?:\s*[a-zA-Z]+\.?)?)\s*(.*)$", chosen)
    quantity, tail = (lead[1], lead[2]) if lead else (chosen, "")
    text = f"{quantity} {name}"
    if tail:
        text += f" {tail}"
    if extras:
        text += f" ({', '.join(extras)})"
    return text


def _starts_with_quantity(line: str) -> bool:
    parsed = parse_ingredient_line(line)
    return bool(parsed and parsed["quantity"] is not None)


def _duration(text: str) -> int | None:
    """'1 h 10 min', '1h10', '45 minutos', '1,5 horas' -> minutes."""
    hours = re.search(r"(\d+(?:[.,]\d+)?)\s*(?:h|hr|hrs|hora|horas|hour|hours)(?![a-z])\s*(\d{1,2})?(?!\d)", text)
    minutes = re.search(r"(\d+)\s*(?:min|mins|minuto|minutos|minute|minutes|m|')(?![a-z])", text)
    total = 0
    if hours:
        total += round(float(hours.group(1).replace(",", ".")) * 60)
        if hours.group(2) and not minutes:
            total += int(hours.group(2))  # "1h10"
    if minutes:
        total += int(minutes.group(1))
    return total if (hours or minutes) and total > 0 else None


def _times(key: str) -> dict:
    """{'prep': 15, 'cook': 30, 'total': 45} written on a metadata line."""
    found: dict = {}
    for segment in re.split(r"[·|•;/]|,(?!\d)| - ", key):
        minutes = _duration(segment)
        if minutes is None:
            continue
        kind = None
        for name, labels in (("prep", PREP_LABELS), ("cook", COOK_LABELS), ("total", TOTAL_LABELS)):
            if any(re.search(r"\b" + re.escape(label) + r"\b", segment) for label in labels):
                kind = name
                break
        if kind is None:
            leftover = re.sub(r"[\d.,':]+|\b" + DURATION_UNITS + r"\b", " ", segment)
            if not set(re.findall(r"[a-z]+", leftover)) <= TIME_FILLER:
                continue
            kind = "total"
        found.setdefault(kind, minutes)
    return found


_METADATA_WORDS = re.compile(
    r"\b(?:" + "|".join(sorted({re.escape(w) for w in [
        *PREP_LABELS, *COOK_LABELS, *TOTAL_LABELS, *TIME_FILLER,
        "raciones", "racion", "porciones", "porcion", "personas", "persona", "comensales", "servings", "serving",
        "serves", "people", "pax", "rinde", "yield", "makes", *BOWL_WORDS,
        "calorias", "caloria", "calories", "calorie", "energia", "energy", "kcal", "kj", "proteinas", "proteina",
        "proteins", "protein", "prot", "hidratos de carbono", "carbohidratos", "carbohidrato", "hidratos",
        "carbohydrates", "carbohydrate", "carbs", "grasas totales", "grasas", "grasa", "lipidos", "fats", "fat",
        "saturadas", "saturated", "fibra", "fiber", "fibre", "azucares", "sugar", "sugars", "sal", "salt", "sodio",
        "g", "gr", "mg", "ml", "h", "hr", "hrs", "hora", "horas", "hour", "hours", "min", "mins", "minuto",
        "minutos", "minute", "minutes", "m", "por", "per", "plato", "portion", "receta", "completa", "whole",
        "recipe", "de", "y", "and", "the", "of", "para", "macros", "valores", "nutricionales", "info", "nutricional",
    ]}, key=len, reverse=True)) + r")\b"
)


def _mostly_metadata(key: str) -> bool:
    """True for 'Para 4 personas · 45 min' or 'Calorías: 463 kcal'; false for a
    title or a step that happens to mention a time or a quantity."""
    leftover = _METADATA_WORDS.sub(" ", key)
    return len(re.findall(r"[a-z]{2,}", leftover)) <= 1


def _servings(key: str) -> int | None:
    match = (re.search(r"\b(\d{1,3})\s*" + SERVING_WORDS + r"\b", key)
             or re.search(r"\b" + SERVING_LABELS + r"\s*:?\s*(\d{1,3})\b", key))
    if match and 1 <= int(match.group(1)) <= 100:
        return int(match.group(1))
    return None


def _sentences(key: str) -> list[str]:
    return [s.strip(" .!?") for s in re.split(r"(?<=[.!?])\s+", key) if s.strip(" .!?")]


def _is_description(line: str) -> bool:
    """'330 calories. 50g protein. Quick and easy.' is a description, not a title."""
    return len(_sentences(normalize(line))) >= 2


def _number(text: str) -> float:
    return float(text.replace(",", "."))


def _nutrition(key: str) -> dict:
    """Nutrients written on a line: {'kcal': 463.0, 'protein': 31.0, ...}."""
    values = {}
    # "1938 kJ / 463 kcal": the number before kcal, never the kJ. "~342 cals" and
    # "approx. 30 g" are approximate values written by the source: read as written.
    energy = (re.search(NUMBER + r"\s*(?:kcal|cals?)\b", key)
              or re.search(ENERGY_LABEL + r"\s*[:=\-]?\s*" + APPROX + NUMBER + r"(?![\d.,]|\s*kj)", key))
    if energy:
        values["kcal"] = _number(energy.group(1))
    for name, label in NUTRIENT_LABELS.items():
        for pattern in (label + r"\s*[:=\-]?\s*" + APPROX + NUMBER, NUMBER + r"\s*g?\s*(?:de\s+)?" + label):
            for match in re.finditer(pattern, key):
                context = key[max(0, match.start() - 12):match.end() + 12]
                if name == "fat" and "satur" in context:
                    continue  # "grasas saturadas", "saturated fat"
                values.setdefault(name, _number(match.group(1)))
                break
            if name in values:
                break
    return values


def _basis(key: str) -> str | None:
    if re.search(r"\b(?:por|per)\s*100\s*(?:g|gr|ml)\b", key):
        return "per100"
    if re.search(r"\b(?:por|per)\s*(?:1\s*)?(?:racion|porcion|persona|serving|portion|plato|plate|bowl|bol|cuenco)", key):
        return "perServing"
    if re.search(r"receta completa|toda la receta|total de la receta|whole recipe|entire recipe", key):
        return "wholeRecipe"
    return None


def _platform(url: str, text_key: str) -> str:
    if url:
        host = normalize(url)
        return next((name for domain, name in PLATFORM_DOMAINS if domain in host), "Web")
    return "Cookidoo" if "cookidoo" in text_key else ""


def _format(value: float) -> str:
    return str(int(value)) if value == int(value) else str(value).replace(".", ",")


def _merge_value_lines(lines: list[str]) -> list[str]:
    """'Raciones' followed by '4 raciones' -> 'Raciones: 4 raciones'."""
    merged, i = [], 0
    while i < len(lines):
        label = normalize(lines[i]).rstrip(":").strip()
        if label in VALUE_LABELS and i + 1 < len(lines) and re.search(r"\d", lines[i + 1]):
            merged.append(f"{lines[i].rstrip(':')}: {lines[i + 1]}")
            i += 2
        else:
            merged.append(lines[i])
            i += 1
    return merged


# ---------------------------------------------------------------------------


def parse_recipe_text(text: str) -> ParsedText:
    text = text or ""
    text_key = normalize(text)
    lines = _merge_value_lines([line for line in (_clean(raw) for raw in text.splitlines()) if line])
    has_headings = any(
        _heading(normalize(line), INGREDIENT_HEADINGS, True) or _heading(normalize(line), STEP_HEADINGS, False)
        or ((index > 0 or line.rstrip().endswith(":")) and _section_heading(line, lines[index + 1:index + 4]))
        for index, line in enumerate(lines)
    )

    url_match = re.search(r"https?://\S+", text)
    url = url_match.group(0).rstrip(").,;") if url_match else ""
    tags: list[str] = []
    for tag in re.findall(r"#(\w+)", text):
        if normalize(tag) not in {normalize(t) for t in tags}:
            tags.append(tag)

    title = ""
    description: list[str] = []
    ingredients: list[str] = []
    steps: list[str] = []
    servings = None
    times: dict = {}
    nutrients: dict = {}
    basis = None
    category = ""
    mode = "unknown"
    pending_quantity = ""

    for index, line in enumerate(lines):
        key = normalize(line)
        bare = key.rstrip(":").strip()

        if url and url in line and len(line) <= len(url) + 3:
            continue  # the link on its own line
        if re.fullmatch(r"(#\w+[\s,]*)+", line) or bare in IGNORED_LINES:
            continue
        if _heading(key, INGREDIENT_HEADINGS, True):
            mode = "ingredients"
            servings = servings or _servings(key)  # "Ingredientes para 4 personas"
            continue
        if _nutrition_heading(key):
            mode = "nutrition"
            basis = basis or _basis(key)
            servings = servings or _servings(key)  # "Macros (per bowl — 1 serving)"
            continue
        if _heading(key, STEP_HEADINGS, False):
            mode = "steps"
            continue
        if (mode in ("unknown", "ingredients") and (title or line.rstrip().endswith(":"))
                and _section_heading(line, lines[index + 1:index + 4])):
            mode = "ingredients"
            servings = servings or _servings(key)  # "NUGGETS (makes about 23, serves 2):"
            continue
        category_match = re.fullmatch(r"(?:categoria|category|tipo de comida|meal)\s*:\s*(\w+)", bare)
        if category_match and category_match.group(1) in MEAL_WORDS:
            category = category or MEAL_WORDS[category_match.group(1)]
            continue

        if mode == "ingredients":
            line = _quantity_first(line)  # "Greek yogurt — ⅓ cup / 60g" -> "60g Greek yogurt (⅓ cup)"
            key = normalize(line)

        line_nutrients = _nutrition(key)
        line_basis = _basis(key)
        if mode == "nutrition":
            if not line_nutrients and not line_basis and len(line.split()) >= 6:
                description.append(line)  # a tip after the macros: "They keep 3-4 days in the fridge."
                continue
            for name, value in line_nutrients.items():
                nutrients.setdefault(name, value)
            basis = basis or line_basis
            continue

        starts_with_quantity = _starts_with_quantity(line)
        is_ingredient = mode == "ingredients" and starts_with_quantity
        found_servings, found_times = None, {}
        if mode != "steps" and not is_ingredient:
            found_servings = _servings(key)
            found_times = _times(key)
        nutrition_line = not is_ingredient and bool(line_nutrients) and bool(
            "kcal" in key or line_basis or len(line_nutrients) >= 2 or NUTRIENT_START.match(key)
        )
        basis_line = bool(line_basis) and len(key) <= 40  # "Por 1 ración" on its own line
        if (found_servings or found_times or nutrition_line or basis_line) and _mostly_metadata(key):
            servings = servings or found_servings
            for kind, minutes in found_times.items():
                times.setdefault(kind, minutes)
            if nutrition_line:
                for name, value in line_nutrients.items():
                    nutrients.setdefault(name, value)
            basis = basis or line_basis
            continue

        if mode == "unknown" and (has_headings or not title) and _is_description(line):
            # "330 calories. 50g protein. Done in 5 minutes.": a description; its
            # sentences may still give the time or the servings. A paragraph that
            # starts "Giant Protein Reese’s — The best…" starts with the name.
            named = re.match(r"(?P<name>[^.!?]{3,80}?)\s+[—–-]\s+(?P<rest>.+)$", line)
            if not title and named:
                title = named["name"].strip()
                description.append(named["rest"].strip())
            else:
                description.append(line)
            for sentence in _sentences(key):
                if _mostly_metadata(sentence):
                    servings = servings or _servings(sentence)
                    for kind, minutes in _times(sentence).items():
                        times.setdefault(kind, minutes)
            continue

        if mode == "unknown" and not title:
            title = line
            # "…chicken nuggets made in 15 minutes": a labelled time in the title counts.
            for kind, minutes in _times(key).items():
                times.setdefault(kind, minutes)
            continue

        if mode == "ingredients" and re.match(r"\d{1,2}[.)]\s", line) and len(line) > 40:
            mode = "steps"  # numbered steps right after the ingredients, without a heading

        if mode == "ingredients":
            if line.endswith(":") and not re.search(r"\d", line):
                continue  # "Para la salsa:"
            if not pending_quantity and _quantity_only(line):
                pending_quantity = line + " "  # "400 g" with the name on the next line
                continue
            ingredients.append(pending_quantity + line)
            pending_quantity = ""
        elif mode == "steps":
            steps.append(line)
        elif has_headings:
            description.append(line)
        elif starts_with_quantity and len(line) <= 70 and not re.match(r"\d{1,2}[.)]\s", line):
            ingredients.append(line)  # a caption without headings
        else:
            steps.append(line)
    if pending_quantity:
        ingredients.append(pending_quantity.strip())

    for tag in tags:
        if not category and normalize(tag) in MEAL_WORDS:
            category = MEAL_WORDS[normalize(tag)]
    thermomix = bool(THERMOMIX_PATTERN.search(text_key))
    platform = _platform(url, text_key)

    form = {
        "name": title,
        "description": "\n".join(description),
        "category": category,
        "tags": ", ".join(tags),
        "source_url": url,
        "source_platform": platform,
        "servings": str(servings) if servings else "",
        "prep_minutes": str(times["prep"]) if "prep" in times else "",
        "cook_minutes": str(times["cook"]) if "cook" in times else "",
        "total_minutes": str(times["total"]) if "total" in times else "",
        "ingredients": "\n".join(ingredients),
        "instructions": "\n".join(steps),
        "kcal": "", "protein": "", "carbohydrates": "", "fat": "",
        "nutrition_basis": "perServing",
        "thermomix": thermomix,
        "source_text": text.strip(),
    }
    found: list[str] = []
    check: list[str] = []

    if title:
        found.append(f"Título: {title}")
    else:
        check.append("Título: no encontrado")
    if ingredients:
        found.append(f"{len(ingredients)} ingrediente" + ("s" if len(ingredients) != 1 else ""))
    else:
        check.append("Ingredientes: no encontrados")
    if steps:
        found.append(f"{len(steps)} paso" + ("s" if len(steps) != 1 else ""))
    else:
        check.append("Instrucciones: no encontradas")
    if servings:
        found.append(f"Raciones: {servings}")
    else:
        check.append("Raciones: no encontradas (obligatorio)")
    if times:
        names = {"prep": "preparación", "cook": "cocción", "total": "total"}
        found.append("Tiempo: " + ", ".join(f"{names[k]} {v} min" for k, v in times.items()))
    else:
        check.append("Tiempo: no encontrado")

    if basis == "per100":
        check.append("Nutrición por 100 g: NutriFit necesita valores por ración o de la receta completa; no se ha rellenado")
    elif nutrients:
        for name in ("kcal", "protein", "carbohydrates", "fat"):
            if name in nutrients:
                form[name] = _format(nutrients[name])
        form["nutrition_basis"] = basis or "perServing"
        missing = [label for name, label in (("kcal", "calorías"), ("protein", "proteínas"),
                                             ("carbohydrates", "carbohidratos"), ("fat", "grasas"))
                   if name not in nutrients]
        basis_text = {"perServing": "por ración", "wholeRecipe": "receta completa"}.get(basis or "")
        if missing:
            check.append("Nutrición incompleta: falta " + ", ".join(missing))
        else:
            found.append("Nutrición completa" + (f" ({basis_text})" if basis_text else ""))
        if not basis:
            check.append("Nutrición: comprueba si los valores son por ración o de la receta completa")
    else:
        check.append("Nutrición: no encontrada")

    if category:
        found.append(f"Categoría: {CATEGORIES[category]}")
    if thermomix:
        found.append("Thermomix: sí (el texto lo menciona)")
    if platform:
        found.append(f"Origen: {platform}")
    if tags:
        found.append("Etiquetas: " + ", ".join(tags))
    return ParsedText(form=form, found=found, to_check=check)
