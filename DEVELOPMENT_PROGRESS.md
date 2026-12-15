# NutriFit: progreso del desarrollo

Última actualización: 2026-12-15

Estados: ✅ completada (todos sus criterios verificados) · 🟡 implementada, verificación pendiente · ⏳ no iniciada

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Fundamentos y almacenamiento local | ✅ Completada (CI run 46745946071) |
| 2 | Biblioteca de recetas | ✅ Completada, versión básica (CI run 46751399989) |
| 3 | Motor nutricional | ✅ Completada, versión básica (CI run 46933386517) |
| 4 | Diario alimentario | ✅ Completada, versión básica (CI run 46934186076) |
| 5 | Perfiles independientes (un perfil por iPhone) | ✅ Completada, versión básica (CI run 47816271622) |
| 6 | Historial y visualización | ✅ Completada, versión básica (CI run 47816271622) |
| 7 | Importación de recetas (texto pegado o .txt; carpeta del generador de recetas) | ✅ Completada, versión básica (CI run 49140708997) |
| 8 | Agua y notificaciones | ✅ Completada, versión básica (CI run 47820548578) |
| 9 | Biblioteca compartida (carpeta de iCloud Drive) y copias de seguridad | ✅ Completada, versión básica; corregida tras probarla (CI run 49140708997); falta comprobarla con dos iPhone reales |
| Extra | Plan semanal y lista de la compra | ✅ Completado, versión básica (CI run 49653775682) |
| 10 | Finalización y optimización | ⏳ |

---

## Fase 1: Fundamentos y almacenamiento local

**Criterio de finalización:** la aplicación compila, inicia correctamente y puede guardar, recuperar, modificar y eliminar datos de prueba.

### Implementado

- **Proyecto Xcode** `NutriFit.xcodeproj` (iOS 18, solo iPhone, Swift 6, sin dependencias externas). Usa carpetas sincronizadas: los archivos nuevos se incluyen solos.
- **Paquete `NutriFitKit`** con dos módulos:
  - `NutriFitCore` (Swift puro): `Nutrients`, `MealType`, `DayKey`, `NutriFitError`, reglas de validación y `ProfileSession`.
  - `NutriFitData` (SwiftData): modelos `Recipe`, `Profile`, `DiaryEntry`, `WaterEntry`; `PersistenceController` con dos archivos (`Library.store`, `Private.store`); `ProfileStore`, `RecipeStore`, `DiaryStore`, `WaterStore` con crear/leer/modificar/eliminar.
- **Separación inicial de datos**: almacén compartido y privado en archivos distintos; diario y agua solo accesibles mediante stores limitados a un perfil; borrar un perfil borra sus datos y nada más.
- **Gestión de errores**: `NutriFitError` con mensajes en inglés, `rollback` si falla una escritura, alerta común en la interfaz, pantalla de error de arranque sin borrar datos.
- **Navegación básica**: primera ejecución → crear perfil → cuatro pestañas (Home, Recipes, Diary, Profile).
- **Profile** (funcional): ver el perfil activo, añadir un segundo perfil, cambiar de perfil, renombrar y eliminar (con confirmación). Máximo dos perfiles.
- **Home, Recipes, Diary**: muestran un aviso honesto de función pendiente. No hay datos ficticios.
- **CI** (`.github/workflows/ci.yml`, rama `intento-2`): pruebas del paquete en macOS, compilación de la app y pruebas de interfaz en el simulador iOS, y `NutriFit.ipa` sin firmar (artefacto descargable).

### Pruebas

| Conjunto | Pruebas | Dónde | Resultado |
|---|---|---|---|
| `NutriFitCoreTests`: nutrientes, días, validación, sesión de perfil | 35 (más casos parametrizados) | Windows (Swift 6.4.3) y macOS | ✅ 35/35 en ambos |
| `NutriFitDataTests`: CRUD de perfiles, recetas, diario y agua; separación de perfiles; persistencia en disco al cerrar y reabrir; filas en el archivo correcto | 16 | CI, macOS 15 (`swift test`) | ✅ 16/16 |
| `NutriFitUITests`: la app arranca, crea perfil, muestra las 4 pestañas, añade y cambia de perfil | 2 | CI, simulador iOS | ✅ 2/2 |
| Compilación Debug (simulador) y Release (iphoneos, sin firmar) | – | CI, Xcode 26.2 | ✅ Sin errores ni avisos en el código del proyecto |

**Criterio de finalización cumplido:** compila, arranca (pruebas de interfaz) y guarda/recupera/modifica/elimina datos, que se conservan al cerrar y reabrir (pruebas de datos en disco).

### Correcciones durante la fase

1. Una prueba abría `Library.store` en solo lectura con un esquema parcial y Core Data intentaba migrarlo. Se sustituyó por una comprobación directa con SQLite.
2. **Hallazgo:** SwiftData crea las *tablas* de todos los modelos en los dos archivos. Se verificó contando filas que los *datos* sí van al archivo correcto (recetas solo en `Library.store`; perfiles, diario y agua solo en `Private.store`). La prueba lo comprueba en cada ejecución. No afecta a la privacidad: la compartición (Fase 9) nunca copia archivos de base de datos, solo exporta recetas.

### Limitaciones de las pruebas

- Las pruebas de datos se ejecutan en macOS (mismo framework SwiftData que iOS), no en el simulador iOS: Xcode no ejecuta las pruebas Swift Testing del paquete desde el esquema de la app. Las pruebas de interfaz sí cubren la app real en el simulador.
- No se ha probado en un iPhone físico (requiere instalar con AltStore).

### Cómo probar en Windows

```powershell
cd "Packages\NutriFitKit"
swift test
```

---

## Fase 2: Biblioteca de recetas

**Criterio de finalización:** todas las operaciones funcionan y los datos permanecen guardados al cerrar y abrir la aplicación.

Enfoque acordado: **versión básica pero funcional**; se perfeccionará después.

### Implementado

- **Modelo `Recipe`** con todos los campos pedidos: título, descripción, ingredientes (cantidad, unidad, nombre, en orden), instrucciones, raciones, tiempo de preparación, tipo de comida, categoría, calorías, proteínas, carbohidratos, grasas, fuente, foto, notas y favorito. Los ingredientes son registros propios (`RecipeIngredient`) que se borran con su receta.
- **Ingredientes escritos uno por línea** («200 g garbanzos», «1/2 tsp salt», «2 huevos»): `IngredientLineParser` separa cantidad (enteros, decimales con punto o coma, fracciones, ½), unidad (métricas y de cocina, en inglés y español) y nombre. Lo que no entiende lo conserva como nombre: no se pierde nada de lo escrito.
- **Nutrición manual** «por ración» o «de toda la receta». Se guarda tal como se introdujo (sin convertir ni redondear) y se calcula lo otro. Si se introdujo para toda la receta, cambiar las raciones mantiene los totales y recalcula por ración. Hay que rellenar los cuatro valores o ninguno: un dato parcial no se presenta como completo.
- **Categorías** Breakfasts, Meals, Dinners, Thermomix, y **Favorites** (todas las marcadas como favoritas).
- **Búsqueda** por título, descripción e ingredientes, sin distinguir mayúsculas ni acentos.
- **Filtros combinables** por ración: calorías máx., proteína mín., carbohidratos máx., grasa máx.; tiempo máx.; tipo de comida. Las recetas sin ese dato se ocultan mientras el filtro está activo.
- **Duplicados**: mismo título (sin mayúsculas ni acentos), o título parecido con ingredientes parecidos. Se muestran la receta existente y la nueva; el usuario elige «Save Anyway» o «Keep Editing». Nunca se fusiona ni se borra nada.
- **Interfaz**: lista con chips de categoría, buscador, filtros, detalle con tabla por ración y total, editor completo con foto (reducida a 1600 px en JPEG), favorito desde el detalle o deslizando, borrado con confirmación.
- Campos numéricos como texto con analizador propio (`NumberInput`): admite coma o punto y no pierde el último valor si se pulsa «Save» con el teclado abierto.

### Pruebas

| Conjunto | Pruebas | Dónde | Resultado |
|---|---|---|---|
| `NutriFitCoreTests` (total) | 76 | Windows y macOS | ✅ 76/76 |
| — nuevas: analizador de ingredientes, nutrición por ración/total, sin redondeo, borradores, formulario, filtros, duplicados, formato | 41 | | ✅ |
| `NutriFitDataTests` (total) | 24 | CI, macOS | ✅ 24/24 |
| — nuevas: todos los campos guardados y leídos, editar sin ingredientes huérfanos, edición inválida sin cambios, borrado en cascada, favoritos, filtros desde el store, duplicados sin fusionar, persistencia en disco, ingredientes solo en `Library.store` | 8 + 1 ampliada | | ✅ |
| `NutriFitUITests` (total) | 4 | CI, simulador iOS | ✅ 4/4 |
| — nuevas: crear receta con nutrición → aparece con kcal/proteína por ración → detalle → favorito → filtros de categoría → búsqueda → borrar con confirmación; aviso de duplicado y «Save Anyway» | 2 | | ✅ |
| Compilación Debug y Release | – | CI | ✅ Sin avisos en el código del proyecto |

Corrección durante la fase: un error de concurrencia de Swift 6 en la etiqueta del selector de fotos (el CI lo detectó; corregido).

### Limitaciones conocidas (para perfeccionar después)

- Nutrición solo manual; el cálculo desde los ingredientes llega en la Fase 3.
- Los ingredientes se editan como texto (una línea por ingrediente), no fila a fila.
- La lista no muestra miniaturas de las fotos.
- Cada iPhone tiene su propia biblioteca hasta la Fase 9 (carpeta compartida).
- No probado en un iPhone físico.

---

## Fase 3: Motor nutricional

**Criterio de finalización:** los resultados son correctos, las conversiones son coherentes y los datos incompletos se identifican correctamente.

### Implementado

- **Catálogo local de 145 alimentos** generado a partir de **USDA FoodData Central, SR Legacy** (dominio público), sin valores inventados: energía, proteína, carbohidratos y grasa por 100 g tal como se publican. Cada alimento cita su registro FDC. Alias en español para buscar («garbanzos cocidos», «pechuga de pollo»). Se regenera con `tools/catalog/` (ver su README).
- **Estado del alimento**: crudo, cocinado, en conserva o procesado; se muestra siempre al elegir.
- **Conversión de unidades**: masa (g, kg, mg); volumen (ml, cl, dl, l; cucharadita 5 ml, cucharada 15 ml, taza métrica 250 ml) **solo** si USDA midió la densidad de ese alimento (100 ml no se asumen 100 g); unidades y lonchas con el peso de una porción USDA citada («1 large» huevo = 50 g). Pellizco, lata o ración: no convertibles → pendiente.
- **Motor** (`NutritionEngine`): calcula por ingrediente y por receta, total y por ración, a precisión completa. Estados: **Complete**, **Estimated** (se usaron densidades o pesos medios) y **Partial** (hay ingredientes pendientes; los totales son un mínimo).
- **Coincidencia de ingredientes**: en el detalle de la receta, tocar un ingrediente → resultados del catálogo (nunca se asigna automáticamente), **Open Food Facts** opcional con conexión, o **valores manuales** por 100 g / 100 ml. Si falta el peso de una unidad o loncha, se puede introducir. Cada resultado muestra cuánto aportaría el ingrediente.
- El alimento elegido se guarda **copiado** con el ingrediente: el cálculo funciona sin conexión y no cambia si cambia una base de datos.
- **Valores manuales conservados**: el cálculo se ofrece en «Calculated from Ingredients» con el botón «Use Calculated Values»; si hay valores introducidos a mano, se pide confirmación. Editar los números los vuelve a marcar como manuales. Al editar una receta se conservan las coincidencias de los ingredientes cuyo nombre no cambia.
- Sin redondeos intermedios; el editor conserva los valores exactos si no se tocan y escribe los tercios como fracción («1/3»).

### Pruebas

| Conjunto | Total | Dónde | Resultado |
|---|---|---|---|
| `NutriFitCoreTests` | 99 (23 nuevas: motor con casos conocidos —150 g pollo = 180 kcal; 250 ml leche = 157,3 kcal con densidad USDA; 1 cucharada de aceite = 121,1 kcal; 2 huevos; lonchas—, crudo/cocinado, pendientes, ml/g, estados, sin redondeo, raciones, catálogo coherente y fiel a USDA, búsqueda ES/EN, Open Food Facts, precisión del formulario) | Windows y macOS | ✅ |
| `NutriFitDataTests` | 32 (8 nuevas: vincular, aplicar cálculo, valores manuales nunca sobrescritos, coincidencias conservadas al editar, valores tecleados → manuales, sin datos → error, alimento manual, persistencia) | CI, macOS | ✅ |
| `NutriFitUITests` | 5 (1 nueva: vincular dos ingredientes del catálogo, ver «= 180 kcal», estado Complete, «Use Calculated Values» → 545 kcal) | CI, simulador iOS | ✅ |

Correcciones: la prueba de interfaz no daba foco al editor de ingredientes (quedaba en el borde inferior de la pantalla); se corrigió el desplazamiento en la prueba.

### Limitaciones conocidas

- El catálogo es de EE. UU. (USDA); algunos productos españoles se buscan mejor en Open Food Facts o con valores manuales.
- Open Food Facts depende de datos de la comunidad y de conexión; no se ha probado en un iPhone físico.

---

## Fase 4: Diario alimentario

**Criterio de finalización:** el diario registra correctamente todos los alimentos y calcula los totales diarios a partir de ellos.

### Implementado

- **Cuatro comidas**: Breakfast, Lunch, Snack, Dinner.
- **Añadir a una comida**:
  - **Foods**: catálogo local, Open Food Facts (con conexión) o valores manuales.
  - **Recipes**: recetas de la biblioteca con nutrición (las que no tienen datos aparecen desactivadas).
  - **Custom**: comida personalizada con nombre y valores de una ración (por ejemplo, «Restaurant dinner»).
- **Cantidades**: gramos, mililitros (solo si el alimento tiene densidad medida), unidades y lonchas (con el peso USDA citado), y fracciones o múltiplos de ración (0,5 · 1 · 1,5 · 2…). Solo se ofrecen las unidades que se pueden calcular; una cantidad imposible es un error, nunca una suposición. Vista previa de los nutrientes al escribir.
- **Cada entrada guarda** la cantidad, la unidad, el estado (completo, estimado, parcial), los nutrientes consumidos y una copia de su origen. Al **cambiar la cantidad** se recalcula desde ese origen; si la receta se edita o se borra después (por ejemplo, el otro usuario), el historial no cambia y la cantidad se puede seguir modificando.
- **Resumen por comida y diario** (`DaySummary`): calorías, proteínas, carbohidratos y grasas; avisa si hay datos parciales o estimados. El agua no se mezcla.
- **Historial básico**: día anterior/siguiente, selector de fecha y «Today». Editar (cantidad, comida) y borrar entradas pasadas, con confirmación.
- **Home**: resumen de hoy y las cuatro comidas con botón «+»; botón «+» general que sugiere la comida según la hora.
- **Recipes**: botón «Add to Diary» en el detalle de cada receta.
- Separación por perfil: todas las consultas del diario filtran por el perfil activo.

### Pruebas

| Conjunto | Total | Resultado |
|---|---|---|
| `NutriFitCoreTests` | 114 (15 nuevas: gramos, recálculo, ml con densidad, unidades y lonchas, raciones 0,5/1/2, receta parcial, comida personalizada, cantidades inválidas, unidades ofrecidas siempre calculables para los 145 alimentos, serialización del origen, resumen diario, comida sugerida por hora) | ✅ Windows y macOS |
| `NutriFitDataTests` | 38 (6 nuevas: registrar alimento, cambiar cantidad/comida/día, receta editada y borrada sin afectar al diario, comida personalizada y resumen, separación por perfil, persistencia) | ✅ CI macOS |
| `NutriFitUITests` | 7 (2 nuevas: 150 g de pollo → 180 kcal, cambiar a 200 g → 240 kcal, día anterior vacío, segundo perfil con diario vacío; receta 2 raciones + comida personalizada → total 1.400 kcal) | ✅ CI simulador iOS |
| Compilación Debug y Release | – | ✅ sin avisos en el código del proyecto |

Correcciones durante la fase (todas en pruebas, no en la app): un contenedor SwiftData liberado antes de tiempo en una prueba de datos; el total con separador de miles («1,400»); desplazamiento hasta los ingredientes tras añadir «Add to Diary».

### Limitaciones conocidas

- Historial semanal y mensual con gráficos: Fase 6.
- Objetivos y progreso: Fase 5.
- No hay «comidas guardadas» reutilizables ni lista de recientes (mejora futura).
- No probado en un iPhone físico.

---

## Fase 5: Perfiles independientes (y revisión de la Fase 2 según tus comentarios)

**Criterio de finalización:** cambiar de perfil nunca mezcla ni muestra información privada del otro usuario.

### Decisiones del usuario aplicadas

- **Un perfil por iPhone** (cada persona usa NutriFit en su propio iPhone). La capa de datos sigue separando los datos por perfil y las pruebas de separación crean dos perfiles a propósito.
- **Thermomix es un método de preparación** (Thermomix, Air Fryer, Oven, Stovetop, Microwave, Grill, Slow Cooker, No Cooking), filtrable.
- **Etiquetas de comida múltiples** (Breakfast, Lunch, Snack, Dinner) en lugar de «categoría» y «tipo de comida»: una receta puede servir para varias comidas; se usan para buscar, filtrar y sugerir. Las recetas antiguas se migran solas al abrir la app.
- **Añadir a una comida**: Recipes (por defecto) y Custom; sin buscador de alimentos sueltos (el catálogo sigue para los ingredientes).

### Implementado

- Objetivo (Muscle Gain / Maintenance / Weight Loss) y objetivos diarios de calorías y macros **introducidos por el usuario**, editables en cualquier momento. Nada se calcula ni se recomienda. El tipo de objetivo es **solo descriptivo** (no cambia ningún cálculo).
- Alimentos que no te gustan como **lista** (uno por fila; también se puede escribir separado por comas). Las recetas que los contienen **se ocultan** en la biblioteca, con un botón para mostrarlas («Contains lentejas · a food you don't like»), y **nunca se sugieren**. Las preferencias son una nota y no filtran.
- Home: anillo de calorías y barras de macros frente al objetivo; **próxima comida según la hora** (y las horas de comida del perfil), con botón «Add Dinner» y hasta 3 recetas que encajan con lo que queda del objetivo («Good fit» / «Close fit»), excluyendo alimentos que no te gustan.

## Fase 6: Historial y visualización

**Criterio de finalización:** los gráficos y estadísticas reflejan correctamente los registros almacenados.

- Diary con **Day / Week / Month**.
- Gráfico de barras por día (Swift Charts) de calorías, proteínas, carbohidratos o grasas, con la **línea de tu objetivo**. Barras naranjas si el día incluye recetas con datos parciales.
- Días sin registros: **huecos, no ceros**. Medias **solo de días registrados**; días dentro de ±10 % del objetivo.
- **Tocar una barra** muestra los datos de ese día (en lugar de las medias), con «Open This Day».
- Lista de días para abrir cualquiera; navegación a semanas y meses anteriores.

### Pruebas (CI run 47816271622)

| Conjunto | Total | Resultado |
|---|---|---|
| `NutriFitCoreTests` + `NutriFitDataTests` | 182 (nuevas: objetivos y validación, preferencias y coincidencias, sugerencias y reparto del objetivo, horario de comidas y próxima comida, etiquetas y migración, filtro por método, historial semana/mes con huecos y medias, objetivos independientes por perfil, un solo perfil por iPhone) | ✅ |
| `NutriFitUITests` | 9 (nuevas: objetivos → progreso → próxima comida a las 20:00 → sugerencia registrada; semana con media de días registrados y abrir un día; perfil único renombrable) | ✅ |

Incidencias: GitHub no tuvo Macs Apple Silicon disponibles varias horas; se probó en Intel (lento) y se volvió a Apple Silicon. Correcciones en pruebas: tiempos de espera y hora fija para la prueba de la próxima comida.

### Limitaciones

- Tocar una barra no se prueba automáticamente (gesto sobre el gráfico); probado en lógica y vista previa.
- No probado en un iPhone físico.

## Fase 7: Importación de recetas

**Criterio de finalización:** una receta importada queda en revisión y nunca se guarda sin que el usuario la confirme.

- **Primer mecanismo (decisión del usuario): texto pegado.** Recipes → icono de importar → pegar el texto (o «Paste from Clipboard») → «Review» abre el editor con los campos rellenos. No se guarda nada hasta pulsar «Save».
- Reconoce encabezados en español e inglés (Ingredientes/Ingredients, Preparación/Instructions…), raciones, minutos u horas, kcal/proteína/carbohidratos/grasa, la URL como origen y pasos numerados (que no se confunden con ingredientes).
- Indica lo que falta o hay que comprobar: «Nutrition», «Nutrition (only partly found)», «Check that the nutrition values are per serving», «Title», «Ingredients», «Instructions», «Servings». **Nunca inventa valores.**
- Pendiente, uno a uno: webs de recetas y creadores guardados.

### Segundo mecanismo: generador de recetas en el ordenador (2026-12-08)

Sustituye al plan anterior de importar archivos TXT, PDF o DOCX. Decisión del usuario: crear a mano una base de unas 150 recetas en el ordenador, copiando cada receta de Cookidoo, webs o redes sociales, sin búsquedas automáticas, scraping, APIs ni IA.

- **Generador de recetas** (`tools/recipe-builder/`, Python + Tkinter, solo biblioteca estándar). Flujo (corrección del usuario, 2026-12-08: rellenar campo a campo era ineficiente para 150 recetas): **pegar el texto crudo → el programa lo estructura → revisar y confirmar → JSON**. Reconoce título, descripción, ingredientes, pasos, raciones, tiempos de preparación, cocción y total, nutrición (kcal y no kJ, por ración, de la receta o por 100 g, que no se usa), Thermomix, URL y plataforma, hashtags; señala lo que falta. El formulario queda para corregir. Imagen copiada a `images/` con el nombre de la receta (o placeholder), IDs automáticos que no se reutilizan, duplicados por nombre o URL, editar, eliminar con confirmación e `index.json`. El texto pegado se guarda en el JSON (`sourceText`). Ver [tools/recipe-builder/README.md](tools/recipe-builder/README.md) y el formato en [FORMAT.md](tools/recipe-builder/FORMAT.md).
- Hay una **segunda copia para uso diario** fuera del repositorio (`Documents/NutriFit/NutriFit Recipe Builder/`), donde se crea la base de recetas.
- **En la app se mantiene el texto pegado** y se añade **abrir un archivo .txt** (UTF-8, UTF-16 o Windows-1252), que se revisa en el editor igual que el texto pegado. El importador de texto de la app ahora también entiende las páginas de Cookidoo (etiqueta y valor en líneas distintas, kJ/kcal, sección de información nutricional, «Dificultad»).
- **En la app**: Recipes → importar → **Choose Recipe Builder Folder** → elegir la carpeta `NutriFit Recipes` (copiada a iCloud Drive) → lista de revisión → **Import**. Nuevas marcadas; posibles duplicados sin marcar; ya importadas (mismo ID) y archivos ilegibles no seleccionables. Nada se guarda sin pulsar Import.
- El `uuid` del archivo es el ID de la receta en la app: reimportar la carpeta solo añade las que falten, y una receta llegada por la carpeta compartida desde el otro iPhone aparece como ya importada.
- Lo que la app no tiene como campo (otras etiquetas, plataforma, tiempos por separado, nutrición incompleta) va a las **notas**. La nutrición solo se usa si están los cuatro valores. Las fotos se reducen a JPEG de 1600 px.
- El analizador de ingredientes de Python es una copia del de la app (mismas unidades y reglas), con los mismos casos de prueba.

| Pruebas | Dónde | Resultado |
|---|---|---|
| Generador: estructurar texto (Cookidoo, Instagram, web en inglés, pie de foto, casos difíciles), lógica y 3 de la ventana real | Windows, Python 3.13 | ✅ 43/43 (incluye tres textos reales pegados por el usuario) |
| `RecipeFileImporterTests` (archivos del programa de Python, tiempo total) y `RecipeTextImporterTests` (página de Cookidoo, .txt en tres codificaciones) | Windows (Swift 6.4.3) | ✅ 181/181 en `NutriFitCoreTests` |
| `RecipeFolderImportTests`: leer carpeta con imágenes, subcarpeta `recipes`, importar con todos los campos, no duplicar al reimportar, duplicado por título, persistencia | CI, macOS | ✅ (CI run 49140708997) |
| Compilación de la app (pantallas nuevas) | CI | ✅ |

Limitaciones: la elección de carpeta o de archivo .txt es un diálogo del sistema y no tiene prueba de interfaz automática (se prueba en la capa de datos y en la lógica). Editar en el ordenador una receta ya importada no actualiza la de la app. El estructurado se ha probado con textos de ejemplo con la forma de Cookidoo, Instagram y webs; con textos reales puede necesitar ajustes. El generador de escritorio entiende más casos que el importador de texto de la app (tiempos por separado, hashtags, Thermomix, plataforma).

## Fase 8: Agua y notificaciones

**Criterio de finalización:** el agua se registra y se corrige, y los recordatorios se programan según los ajustes del perfil.

- Agua **opcional** (Profile → Track Water) con objetivo diario (250–10 000 ml). Botones +250 / +330 / +500 ml en Home y en Diary. **Para corregir un error, cada registro tiene su botón de quitar.** El agua nunca cuenta calorías.
- Profile → **Reminders & Meal Times**: horas de cada comida, recordatorios de comidas, de agua (cada 1–4 h entre dos horas, máx. 16) y resumen diario. Notificaciones locales, solo con permiso; si no hay permiso, se explica cómo activarlo.
- Las **horas de comida** deciden la «próxima comida» que propone Home.

## Fase 9: Biblioteca compartida y copias de seguridad

**Criterio de finalización:** los cambios de recetas pasan de un iPhone al otro sin perder datos ni tocar los datos privados.

- **Carpeta compartida de iCloud Drive** (sin cuenta de pago): se crea en Archivos, se comparte con el Apple ID de la otra persona y se elige en Profile → Choose Shared Folder en los dos iPhone. Se recuerda con un marcador de seguridad.
- Un archivo JSON por receta (`recipe-<id>.json`). **Solo recetas**: nunca diario, objetivos ni agua.
- Sincroniza al abrir NutriFit y con «Sync Now». Muestra la última sincronización y el resultado («2 new · 1 updated · 3 sent»).
- **Vectores de versión** por iPhone: se distingue «más nuevo», «más antiguo» y «cambiado en los dos». En el último caso la receta muestra un aviso para elegir **Keep This iPhone's Version** o **Use the Other iPhone's Version**; nada se pierde sin elegir.
- **Borrados**: se comparten con una marca de borrado; si el otro iPhone había editado la receta, la edición gana y se conserva.
- **Copia de seguridad**: Profile → Back Up Now guarda un archivo con perfil, objetivos, diario, agua y recetas donde elijas (p. ej. una carpeta privada de iCloud Drive). **Restore** pide confirmación, reemplaza los datos privados y añade solo las recetas que falten (nunca sobrescribe).

### Pruebas (Fases 7–9, CI run 47820548578: 222 pruebas del paquete y 12 de interfaz, todas ✅)

| Conjunto | Nuevas |
|---|---|
| `NutriFitCoreTests` (163 en Windows) | Importador de texto (ES/EN, pasos, nutrición parcial, avisos), planificador de recordatorios, vectores de versión y plan de sincronización, formato de copia. |
| `NutriFitDataTests` | Agua y ajustes del perfil; **dos iPhone simulados con una carpeta común**: crear e importar, privacidad de la carpeta, ediciones en ambos sentidos, conflicto (quedarse con la propia / con la otra), borrados, edición gana a borrado, cambios sin conexión; copia y restauración en un iPhone nuevo. |
| `NutriFitUITests` | Importar texto pegado → revisar → guardar; agua: añadir y quitar un registro; Profile muestra carpeta compartida y copia. |

### Limitaciones

- La elección de carpeta y el guardado de la copia usan los diálogos del sistema, que no se pueden automatizar: se prueban en la capa de datos y en el plan de pruebas manual (Fase 10).
- La sincronización con dos Apple ID reales no se ha probado todavía en iPhones físicos.

---

## Correcciones y cambios tras usar la Fase 9 (2026-12-13, CI run 49140708997, `NutriFit-fase9.1.ipa`)

Peticiones del usuario tras probar `NutriFit-fase9.ipa`:

- **La carpeta compartida no funcionaba.** Causas encontradas en el código:
  1. En Profile había **dos selectores de archivos** (carpeta compartida y restaurar copia) en la misma pantalla; SwiftUI solo presenta uno, así que «Choose Shared Folder…» no abría nada. Ahora hay un único selector para las dos cosas (`SharingAndBackupSections`).
  2. Las recetas creadas o editadas solo se subían al abrir la app o con «Sync Now». Ahora se **envían solas** unos segundos después de crear, editar, marcar favorita, borrar o importar (`RootView` observa las recetas pendientes).
  3. Los archivos que iCloud Drive aún no había descargado (`.recipe-….json.icloud`) se ignoraban, y leerlos podía bloquear la app. Ahora se pide su descarga y se leen en la siguiente sincronización; mientras tanto, esa receta no se sobrescribe.
  4. El error mostraba solo «Could not sync…»; ahora muestra la causa (y si se ha perdido el permiso de la carpeta) y cuántos archivos de recetas hay en la carpeta.
- **Agua**: filas «100 ml» y «50 ml» con − y + (quitan de los últimos registros, nunca por debajo de 0). Los registros del día quedan en un desplegable.
- **Home**: sin el botón «+» de arriba a la derecha; para añadir, «Add <comida>» de la sugerencia y el menú «Add to Another Meal» (o «Add Food» si ya están todas). «Today's Meals» sale de Home: las comidas del día están en Diary.
- La importación de la carpeta del generador lee los archivos en segundo plano (con iCloud pueden tardar en descargarse).
- Las 16 recetas de un PDF del usuario se transcribieron a la biblioteca del generador (`NutriFit Recipes`, recetas 0003–0018).

| Pruebas | Dónde | Resultado |
|---|---|---|
| `NutriFitCoreTests` | Windows | ✅ 181/181 |
| Paquete completo (`NutriFitCoreTests` + `NutriFitDataTests`; nuevas: archivo pendiente de descarga no se sobrescribe, recuento de archivos, quitar agua en pasos, importar carpeta del generador) | CI, macOS | ✅ 249/249 |
| `NutriFitUITests` (incluye `WaterUITests` con −100, +50, +100, −50) | CI, simulador iOS | ✅ 12/12 |
| Compilación Debug y Release, `.ipa` sin firmar | CI | ✅ sin avisos en el código del proyecto |

Corrección durante la verificación: dos expectativas de las pruebas nuevas estaban mal planteadas (el informe de sincronización ahora cuenta los archivos de la carpeta; el ejemplo sin kcal tiene nutrición parcial). El código no cambió.

Limitación: el selector de carpetas es un diálogo del sistema y no se prueba automáticamente; la corrección se basa en el comportamiento conocido de SwiftUI. Hay que comprobarlo en el iPhone.

---

## Plan semanal y lista de la compra (2026-12-15, CI run 49653775682, `NutriFit-fase10-plan.ipa`)

Petición del usuario: planificar la semana y obtener la lista de ingredientes necesarios a partir del plan.

- Pestaña nueva **Plan**, con **Week** y **Shopping List**, y navegación entre semanas (de lunes a domingo).
- **Week**: en cada día, recetas de la biblioteca con su comida y las **raciones que se van a cocinar** (por defecto, las de la receta). **0 raciones = sobras**: sale en el plan, pero no suma a la compra. Se puede cambiar de día, comida y raciones, o quitar.
- **Shopping List**: se calcula siempre desde el plan y las recetas actuales (nunca se guarda). Escala por raciones y junta el mismo ingrediente de varias recetas (singular/plural, acentos, «yogurt/yoghurt», sin las notas de preparación). Solo suma unidades exactas (g+kg, ml+l, cucharadita+cucharada); lo demás se muestra junto («200 g + 1 cup»). Las recetas borradas o sin ingredientes se avisan. Al tocar un ingrediente pasa a «Got It»; si el plan cambia su cantidad, vuelve a «To Buy». Se puede compartir como texto.
- Privado de cada iPhone (no va a la carpeta compartida); incluido en la copia de seguridad (campo opcional: las copias antiguas siguen valiendo y no tocan el plan).
- Modelos nuevos `PlannedMeal` y `ShoppingCheck` en `Private.store` (cambio aditivo).
- El analizador de ingredientes (app y generador) reconoce `cda`, `cdas`, `cdta`, `cdtas`, `cdita` y `cditas`.

| Pruebas | Dónde | Resultado |
|---|---|---|
| `PlanWeekTests`, `ShoppingListTests` | Windows | ✅ 194/194 en `NutriFitCoreTests` |
| Paquete completo, incluido `PlanDataTests` (plan, lista, marcas, privacidad, copia, persistencia) | CI, macOS | ✅ 268/268 |
| `NutriFitUITests`, incluido `PlanUITests` (planificar dos veces → 400 g → comprado → otra semana vacía) | CI, simulador | ✅ 13/13 |

Limitaciones: no une sinónimos («Mayo» y «Mayonnaise», «Paprika» y «Paprika powder»), no agrupa por pasillos, no admite artículos añadidos a mano, y el plan no se apunta solo en el diario.

---

## Decisiones técnicas importantes

| Fecha | Decisión | Motivo |
|---|---|---|
| 2026-12-01 | SwiftUI + SwiftData, sin dependencias externas | Nativo, mínimo código, offline. Ver [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). |
| 2026-12-01 | Lógica en un paquete Swift separado de la interfaz | Se puede probar en Windows sin Mac; obliga a separar la lógica de las vistas. |
| 2026-12-01 | Dos archivos de base de datos (biblioteca / privado) | La compartición futura no puede tocar datos personales. |
| 2026-12-01 | `profileID` como atributo + stores limitados a un perfil | Consultas fiables y separación comprobable con pruebas. |
| 2026-12-01 | Días como entero `yyyymmdd` (`DayKey`) | Independiente de zona horaria; consultas de semana/mes por rango. |
| 2026-12-01 | El diario guarda una copia de los nutrientes | El historial no cambia si se edita o borra una receta compartida. |
| 2026-12-01 | CloudKit desactivado explícitamente (`cloudKitDatabase: .none`) | Sin cuenta de pago no está disponible; además, nada se sube a iCloud sin un diseño deliberado. |
| 2026-12-01 | Máximo dos perfiles | Requisito: la app es para dos personas. |
| 2026-12-01 | Nombre del proyecto corregido a **NutriFit** (el intento 1 usaba «NutiFit») | Requisito explícito de escritura. |
| 2026-12-01 | Desde la Fase 2 solo cambios de esquema aditivos | Los datos ya se usan de verdad; los cambios aditivos los migra SwiftData automáticamente. Cualquier otro cambio requerirá un plan de migración versionado. |
| 2026-12-01 | Nutrición de receta guardada tal como se introdujo, con su base (ración/receta) | Sin conversiones ni redondeos guardados; los totales no cambian al cambiar las raciones si se introdujeron para toda la receta. |
| 2026-12-01 | `RecipeDraft` como estructura común de receta | El editor y los importadores (Fase 7) producen lo mismo; una única validación. |
| 2026-12-02 | Catálogo generado desde USDA SR Legacy como código Swift | Datos oficiales y trazables; sin archivos de recursos, funciona igual en Windows e iOS. |
| 2026-12-02 | Copia del alimento guardada con cada ingrediente | Cálculo offline y estable aunque cambie la fuente. |
| 2026-12-02 | El cálculo nunca se aplica solo | Requisito: conservar los valores manuales; el usuario decide. |
| 2026-12-02 | Cada entrada del diario guarda una copia de su origen | Permite cambiar la cantidad y recalcular sin depender de que la receta o el alimento sigan igual. |
| 2026-12-07 | Sincronización por archivos JSON con vectores de versión | Funciona con una carpeta compartida de iCloud Drive sin cuenta de pago; detecta conflictos reales en lugar de perder cambios. |
| 2026-12-07 | Marcas de borrado (`DeletedRecipe`) y «la edición gana al borrado» | Un borrado se propaga, pero nunca destruye trabajo hecho en el otro iPhone. |
| 2026-12-07 | Copia de seguridad como un único archivo JSON elegido por el usuario | Sin servidores; restaurable en un iPhone nuevo; nunca sobrescribe recetas existentes. |
| 2026-12-08 | Recetas del generador: un JSON por receta con `uuid` estable, que pasa a ser el ID en la app | Reimportar no duplica y encaja con la sincronización entre iPhones (mismo ID). Sin cambios en el esquema de la base de datos. |

## Decisiones del usuario

| Fecha | Decisión |
|---|---|
| 2026-12-01 | **Sin cuenta de Apple Developer de pago.** La biblioteca compartida será una carpeta compartida de iCloud Drive y la instalación se hará con AltStore/SideStore (firma de 7 días renovable). Ver [docs/ARCHITECTURE.md §5](docs/ARCHITECTURE.md#5-biblioteca-compartida-e-icloud-diseño-para-la-fase-9). |
| 2026-12-01 | **GitHub**: mismo repositorio (`Juanamiibo/nutifit`). La rama del intento anterior pasa a llamarse `intento-1-fallido`; este desarrollo va en la rama `intento-2`. |
| 2026-12-02 | Thermomix como método de preparación; añadir a comidas solo con Recipes y Custom. |
| 2026-12-07 | Un perfil por iPhone; etiquetas de comida múltiples; ocultar recetas con alimentos que no gustan; próxima comida según la hora. |
| 2026-12-07 | Importación: empezar solo con texto pegado y añadir los demás mecanismos uno a uno. |
| 2026-12-08 | Base de ~150 recetas creada con un generador en Python (Tkinter, sin dependencias) en dos carpetas: una en el proyecto (`tools/recipe-builder`) y otra de uso diario. Flujo: pegar texto crudo → estructurar → confirmar → JSON. La app importa su carpeta y sigue importando texto pegado y archivos .txt. |

## Errores conocidos

- Ninguno detectado en el código verificado (CI run 47820548578). No probado aún en un iPhone físico.

## Funcionalidades pendientes

Fase 10 (revisión final, guía de instalación en los dos iPhone con AltStore, guía para compartir la carpeta y plan de pruebas manual con dos Apple ID). Importación desde webs. Probar en los dos iPhone la carpeta compartida corregida (0.9.1). Las limitaciones indicadas arriba.
