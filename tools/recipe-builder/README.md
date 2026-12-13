# Generador de recetas de NutriFit

Programa de escritorio (Windows) para crear la base de recetas de NutriFit a partir de **texto pegado**: copias la receta entera desde Cookidoo, una web o una red social, el programa la **estructura**, tú la **revisas y confirmas**, y se guarda como **un archivo JSON por receta** que la app importa.

- Solo Python y su biblioteca estándar (Tkinter). Sin dependencias, sin internet, sin APIs, sin IA, sin bases de datos.
- No inventa nada: lo que no está en el texto queda vacío y se señala para que lo completes o lo dejes vacío.
- Formato de los archivos y cómo los lee la app: [FORMAT.md](FORMAT.md).

## Dónde está

El programa existe en dos carpetas con el mismo código:

| Carpeta | Para qué |
|---|---|
| `Intento 2(bottom top)/tools/recipe-builder/` (esta) | Copia de referencia, dentro del proyecto de la app y con sus pruebas. Los cambios se hacen aquí. Las recetas que crees aquí no se suben a Git. |
| `Documents/NutriFit/NutriFit Recipe Builder/` | Copia de uso diario, fuera del repositorio. Aquí se va creando la base de recetas (`NutriFit Recipes/`). |

Para actualizar la copia de uso diario tras un cambio, copia los tres `.py` (`recipe_builder.py`, `recipe_text.py`, `nutrifit_recipes.py`) encima de los suyos. Las recetas no se tocan.

## Abrir

Doble clic en **`Abrir generador de recetas.bat`**.

Requiere Python 3.10 o posterior para Windows (https://www.python.org/downloads/; incluye Tkinter). También: `python recipe_builder.py`, o con otra carpeta de recetas: `python recipe_builder.py "C:\ruta\a\NutriFit Recipes"`.

## Uso: pegar → estructurar → confirmar

La ventana tiene tres columnas: **recetas guardadas · 1. texto de la receta · 2. revisar y confirmar**.

1. Copia la receta completa en el navegador o la app (título, ingredientes, pasos, raciones, tiempos, nutrición… lo que haya).
2. Pulsa **«Pegar y estructurar»** (o pégala en la columna 1 y pulsa **Ctrl+Enter**).
3. En la columna 2 aparece la receta estructurada y un resumen:
   - ✔ en verde, lo encontrado (título, nº de ingredientes y pasos, raciones, tiempos, nutrición, Thermomix, origen, etiquetas);
   - ⚠ en naranja, lo que falta o conviene comprobar (por ejemplo «Raciones: no encontradas (obligatorio)» o «comprueba si los valores son por ración»).
4. Corrige lo que haga falta y, si quieres, elige una imagen.
5. Pulsa **«✔ Confirmar y guardar»** (Ctrl+S). Se guarda el JSON y la ventana queda vacía para la siguiente receta.

Qué reconoce del texto:

| Dato | Cómo |
|---|---|
| Título | La primera línea que no es un dato (ni enlace, ni hashtags, ni «Dificultad»…). |
| Descripción | Las líneas entre el título y los ingredientes. |
| Ingredientes y pasos | Por sus encabezados en español o inglés («Ingredientes», «Preparación», «Pasos», «Instructions»…). Sin encabezados (un pie de foto), las líneas cortas que empiezan por una cantidad son ingredientes. «400 g» con el nombre en la línea siguiente (Cookidoo) se une. Los subtítulos «Para la salsa:» se omiten. |
| Raciones | «4 raciones», «Para 4 personas», «Raciones: 4», «Serves 4», «Ingredientes para 6 personas». |
| Tiempos | Preparación, cocción y total por separado: «Tiempo de preparación 15 min», «Cook time: 15 min», «Tiempo total 1 h 10 min», «45 minutos». Un paso como «Cocina 40 minutos» sigue siendo un paso. |
| Nutrición | Calorías (kcal, nunca kJ), proteínas, carbohidratos y grasas (no las saturadas), en una línea o con etiqueta y valor en líneas distintas. Detecta si es por ración o de la receta completa; si es **por 100 g** no la rellena (la app necesita valores por ración o de la receta). |
| Thermomix | Si el texto menciona Thermomix, TM6, Varoma, «vel 5», giro inverso o Cookidoo. |
| URL y plataforma | El primer enlace; la plataforma por el dominio (Cookidoo, Instagram, TikTok, YouTube…; otro = Web). |
| Etiquetas y categoría | Los hashtags; si uno es una comida (#cena, #desayuno…), también la categoría. |

El texto pegado se guarda en el JSON (`sourceText`): al abrir una receta guardada vuelve a aparecer en la columna 1.

Antes de guardar se comprueba:
- errores (no se guarda): nombre vacío, raciones fuera de 1–100, números mal escritos, URL sin `http(s)://`…;
- avisos (puedes guardar igualmente): sin ingredientes, sin instrucciones, nutrición incompleta, calorías sospechosas;
- **duplicados**: otra receta con el mismo nombre (sin distinguir mayúsculas ni acentos) o la misma URL.

Otras acciones:
- **Editar**: elige la receta en la lista, corrige y confirma. Si cambias el nombre, su JSON y su imagen se renombran. El ID no cambia nunca. También puedes volver a estructurar su texto (pide confirmación si habías corregido campos).
- **Eliminar**: selecciona la receta → «Eliminar» → confirmar. Se borran su JSON y su imagen. Su número no se reutiliza.
- **Imagen**: «Elegir imagen…» (JPG, PNG, WEBP o HEIC). Al guardar se **copia** a `images/` con el nombre de la receta; sin imagen se usa `images/placeholder.png`.
- Si cambias de receta o cierras con cambios sin guardar, el programa pregunta antes.

## Pasar las recetas a NutriFit

1. Copia la carpeta **`NutriFit Recipes`** entera a iCloud Drive (con iCloud para Windows: `%USERPROFILE%\iCloudDrive`).
2. En el iPhone: NutriFit → Recipes → botón de importar → **Choose Recipe Builder Folder** → elige `NutriFit Recipes`.
3. Revisa la lista: las nuevas aparecen marcadas; las que parecen duplicadas de otra receta de la app, sin marcar; las que ya importaste antes no se pueden marcar. Pulsa **Import**.

Importa en **un solo iPhone**: la carpeta compartida de NutriFit las lleva al otro. Puedes volver a importar la misma carpeta más adelante: solo se añadirán las que falten. Las ediciones que hagas aquí a una receta ya importada **no** se aplican en la app; edítala en la app.

La app también importa una receta suelta pegando su texto o abriendo un archivo `.txt` (Recipes → importar).

## Pruebas

```powershell
cd "tools\recipe-builder"
python -m unittest -v
```

- `test_recipe_text.py`: estructurar textos de Cookidoo, Instagram, una web en inglés y un pie de foto sin encabezados; kJ/kcal, por 100 g, grasas saturadas, tiempos, subtítulos, enlaces y hashtags.
- `test_nutrifit_recipes.py`: lectura de ingredientes (los mismos casos que la app), validación, guardado, imágenes, edición con renombrado, borrado, IDs, duplicados e índice.
- `test_recipe_builder_gui.py`: maneja la ventana real (pegar, estructurar, corregir, confirmar, siguiente receta, duplicado, volver a estructurar, editar con imagen, eliminar).
- En la app, `RecipeFileImporterTests` (Windows y macOS) lee archivos generados por este programa y `RecipeFolderImportTests` (CI, macOS) importa una carpeta completa.

## Archivos

| Archivo | Contenido |
|---|---|
| `recipe_builder.py` | Ventana (Tkinter). |
| `recipe_text.py` | Estructura el texto pegado. |
| `nutrifit_recipes.py` | Validación, ingredientes, archivos, imágenes, duplicados, índice. |
| `Abrir generador de recetas.bat` | Abre el programa sin ventana de consola. |
| `FORMAT.md` | Formato de los archivos. |
| `test_*.py` | Pruebas (solo en esta copia). |
