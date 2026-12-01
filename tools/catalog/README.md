# Catálogo local de alimentos

`Packages/NutriFitKit/Sources/NutriFitCore/Nutrition/FoodCatalogData.swift` se **genera** a partir de **USDA FoodData Central, SR Legacy (abril 2018)**, de dominio público. No se edita a mano.

## Qué se extrae

| Dato | Origen |
|---|---|
| Energía (kcal) | nutriente 1008 por 100 g |
| Proteína | nutriente 1003 por 100 g |
| Carbohidratos | nutriente 1005 (por diferencia) por 100 g |
| Grasa | nutriente 1004 por 100 g |
| Densidad (g/ml) | porción USDA medida en volumen exacto (`fl oz`, `cup`, `tbsp`, `tsp`); si no existe, **no hay densidad** y la app no convierte volumen ↔ peso |
| Peso de 1 unidad / 1 loncha | porción USDA concreta, elegida a mano en `generate.js` (por ejemplo «1 large» huevo = 50 g). No se usan envases de EE. UU. (latas, tarrinas) |

Los nombres en inglés y los alias en español de `selection.json` son traducciones para buscar; no contienen datos nutricionales.

## Regenerar

1. Descargar y descomprimir `FoodData_Central_sr_legacy_food_csv_2018-04.zip` desde https://fdc.nal.usda.gov/download-datasets (en una carpeta aparte).
2. `node dump.js <carpeta-csv> selection.json` → crea `usda_extract.json` y muestra nutrientes y porciones.
3. `node generate.js usda_extract.json selection.json FoodCatalogData.swift`
4. Copiar `FoodCatalogData.swift` a `Packages/NutriFitKit/Sources/NutriFitCore/Nutrition/` y ejecutar `swift test`.

Para añadir un alimento: añadir una fila `[fdc_id, clave, nombre, estado, [alias]]` a `selection.json` y, si procede, su porción de «unidad» o «loncha» en `generate.js`.
