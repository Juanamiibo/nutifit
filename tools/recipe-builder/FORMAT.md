# Formato de los archivos de recetas (versión 1)

Lo escribe el generador de recetas (`nutrifit_recipes.py`) y lo lee NutriFit (`RecipeFileImporter` en `NutriFitCore`). Si cambia algo aquí, hay que cambiar los dos lados y sus pruebas.

## Carpeta

```
NutriFit Recipes/
├── index.json                         índice general (se regenera en cada cambio)
├── recipes/
│   ├── 0001-pollo-al-curry.json       una receta por archivo: <id de 4 cifras>-<nombre>.json
│   └── 0002-lentejas.json
└── images/
    ├── 0001-pollo-al-curry.jpg        imagen de la receta, mismo nombre que su JSON
    └── placeholder.png                imagen de las recetas sin foto
```

Los archivos de `recipes/` son la fuente de verdad. `index.json` se reconstruye a partir de ellos y la app no lo necesita.

## Receta (`recipes/*.json`)

UTF-8, JSON con sangría. Los nombres de los campos están en inglés (como el código de la app).

| Campo | Tipo | Obligatorio | Notas |
|---|---|---|---|
| `format` | texto | sí | Siempre `"nutrifit-recipe"`. |
| `formatVersion` | entero | sí | `1`. La app rechaza versiones mayores que la suya. |
| `id` | entero | sí | Número correlativo (1, 2, 3…). Nunca se reutiliza, aunque se borre una receta. |
| `uuid` | texto | sí | UUID en mayúsculas. **Es el ID de la receta en la app**: importar el mismo archivo dos veces se detecta. No cambia al editar. |
| `name` | texto | sí | 1–150 caracteres. |
| `description` | texto | no | Puede estar vacío. |
| `category` | texto o null | no | `"breakfast"`, `"lunch"`, `"snack"` o `"dinner"` (Desayuno, Comida, Merienda, Cena). |
| `tags` | lista de textos | no | Etiquetas libres. |
| `sourceUrl` | texto | no | Vacío o `http://…` / `https://…`. |
| `sourcePlatform` | texto | no | Cookidoo, Web, Instagram… (texto libre). |
| `servings` | entero | sí | 1–100. |
| `prepMinutes` | entero o null | no | 0–1440. null = desconocido. |
| `cookMinutes` | entero o null | no | 0–1440; preparación + cocción ≤ 1440. |
| `totalMinutes` | entero o null | no | 0–1440. Tiempo total si la fuente lo da (puede incluir reposo). |
| `ingredients` | lista | no | Cada uno: `text` (la línea tal como se escribió), `quantity` (número o null), `unit` (símbolo o null) y `name`. |
| `instructions` | lista de textos | no | Un paso por elemento. |
| `nutrition` | objeto | sí | `basis` (`"perServing"` o `"wholeRecipe"`) y `kcal`, `protein`, `carbohydrates`, `fat` (gramos). **Cada valor puede ser null** si no se conoce. |
| `thermomix` | booleano | sí | Compatible con Thermomix. |
| `image` | texto | sí | Ruta relativa a la carpeta: `images/<archivo>`, o `images/placeholder.png`. |
| `imageIsPlaceholder` | booleano | sí | `true` si la receta no tiene foto propia. |
| `createdAt`, `updatedAt` | texto | sí | Fecha ISO 8601 en UTC. |
| `sourceText` | texto | no | El texto pegado del que se estructuró la receta, tal cual. Sirve para revisarla o volver a estructurarla; la app no lo importa. |

`totalMinutes` y `sourceText` se añadieron después de crear el formato; un archivo sin ellos sigue siendo válido (versión 1).

Unidades (`unit`): `g`, `kg`, `mg`, `ml`, `cl`, `dl`, `l`, `tsp`, `tbsp`, `cup`, `pinch`, `clove`, `slice`, `can`, `piece`, `serving`. El generador usa las mismas reglas que el editor de la app para leer «200 g de pollo», «1/2 cucharadita de sal», «½ taza», «2 huevos»… Lo que no entiende lo deja en `name` («sal al gusto»): nunca se pierde nada.

## Índice (`index.json`)

```json
{
  "format": "nutrifit-recipe-index",
  "formatVersion": 1,
  "updatedAt": "2026-12-08T21:31:56Z",
  "nextId": 3,
  "count": 2,
  "recipes": [
    { "id": 1, "uuid": "…", "name": "Pollo al curry", "category": "lunch", "tags": ["rápida"],
      "servings": 4, "thermomix": true, "nutrition": "complete", "sourcePlatform": "Cookidoo",
      "file": "recipes/0001-pollo-al-curry.json", "image": "images/0001-pollo-al-curry.jpg",
      "imageIsPlaceholder": false, "updatedAt": "…" }
  ],
  "unreadableFiles": []
}
```

`nutrition` vale `complete` (los cuatro valores), `partial` o `none`. `nextId` es el próximo número que se asignará.

## Cómo lo interpreta NutriFit al importar

La app no tiene un campo para todo; lo que no tiene campo propio va a las **notas** de la receta para no perderlo. Nada se inventa.

| Archivo | En la app |
|---|---|
| `name`, `description`, `servings`, `instructions` | Título, descripción, raciones, instrucciones (un paso por línea). |
| `category` + etiquetas con nombre de comida («Cena», «Desayuno», «Comida», «Almuerzo», «Merienda», «Breakfast», «Dinner»…) | Etiquetas de comida (puede tener varias). |
| Resto de `tags` | Notas: «Tags: rápida, sin gluten». |
| `totalMinutes`, o si no `prepMinutes` + `cookMinutes` | Tiempo de la receta. Si hay más de un tiempo, todos van a las notas: «Preparation 10 min · Cooking 25 min · Total 70 min». |
| `thermomix: true` | Método de preparación Thermomix. |
| `sourceUrl` | Origen. La plataforma va a las notas. Sin URL, el origen es la plataforma. |
| `nutrition` con los 4 valores | Nutrición manual con su base (por ración o receta completa). |
| `nutrition` incompleta | La receta queda **sin nutrición** (un dato parcial nunca se presenta como completo) y los valores conocidos van a las notas. |
| `image` (si no es el placeholder) | Foto de la receta, reducida a JPEG de 1600 px como las fotos del editor. |
| `uuid` | ID de la receta: si ya existe en la app, el archivo aparece como «Already in your library» y no se importa. |
