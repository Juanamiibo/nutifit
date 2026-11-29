# Pruebas

## Resumen

| Conjunto | Pruebas | Estado | Dónde se ejecuta |
|---|---|---|---|
| `NutiFitCoreTests` (paquete) | 110 | **Ejecutadas: 110 superadas, 0 fallos** (Swift 6.4.3, Windows x86_64) | `swift test` en Windows/macOS/Linux, y en GitHub Actions |
| `NutiFitTests` (app) | 34 | **Escritas, aún no ejecutadas**: se ejecutan en el simulador iOS de GitHub Actions | GitHub Actions (`.github/workflows/ios.yml`) |
| Sincronización entre dos iPhone reales | Plan manual (abajo) | **No ejecutado** | Dos iPhone con iCloud Drive |

Durante el desarrollo, las pruebas del núcleo encontraron y permitieron corregir errores reales: una expresión regular no válida en ICU que vaciaba el texto de las páginas web, un paso de receta ("cocinar 2 minutos") que se leía como tiempo de preparación y un nombre de sitio mal asignado.

## Cómo ejecutarlas

```powershell
# Núcleo, en este PC
cd Packages\NutiFitCore
swift test
```

Todo lo demás (pruebas de la app en el simulador y compilación del IPA) se ejecuta automáticamente en GitHub Actions con cada `git push`. Los resultados están en la pestaña *Actions* y en el artefacto `build-logs`.

## 13.1 Cálculo nutricional (`NutritionEngineTests`, `FoodCatalogTests`)

| Requisito | Pruebas |
|---|---|
| Cálculo por 100 g | `testPer100GramsReturnsCatalogValues` |
| Cantidades distintas | `testRequirementExampleProtein150g` (20 g/100 g × 150 g = 30 g), `testRealCatalogChickenBreast150g`, `testKilogramsAndOuncesAreExactMassConversions` |
| Por ración | `testRecipeTotalsAndPerServing` (800 kcal / 4 = 200 kcal) |
| Cambio de raciones | `testChangingServingsRecalculatesPerServingOnly`, `testChangingQuantityRecalculates`, `testMissingServingsGivesNoPerServingValue` |
| Ingredientes desconocidos | `testUnknownIngredientMakesRecipePartialAndIsListed`, `testUnknownIngredientIsNotFound` |
| Valores incompletos | `testMissingQuantityIsPartialNotZero`, `testEmptyRecipeIsPartial`, `testManualIngredientValuesCountAsComplete`, `testExcludedIngredientDoesNotMakeRecipePartial`, `testStatusCombinationOrder` |
| Crudo y cocinado | `testRawAndCookedRiceAreDistinctAndNotMixed`, `testRawAndCookedChickenAreDistinct`, `testRawVersusCookedIsAmbiguous`, `testAmbiguousChickenIsNotChosenAutomatically` |
| Redondeo | `testRoundingHalfAwayFromZero`, `testRoundingHappensAfterSumming` |
| Conversiones de unidades | `testVolumeOnlyFoodWithoutDensityCannotBeWeighed` (no asume 1 ml = 1 g), `testVolumeWithDensityIsEstimated`, `testTablespoonUsesFoodSpecificPortion`, `testTeaspoonDerivesDensityFromTablespoonPortion`, `testPieceUsesTypicalWeightAndIsEstimated`, `testPieceWithoutTypicalWeightNeedsInformation`, `testMillilitresOnPer100mlFoodAreExact`, `testGramsOnPer100mlFoodWithoutDensityNeedsDensity`, `testCupIsApproximateEvenForLiquids`, `testServingsUseDeclaredServingSize`, `testInvalidQuantityIsRejected` |
| Valores manuales conservados | `testManualRecipeValuesArePreservedUntilRecalculated` (también tras codificar/decodificar) |
| Diario y comidas personalizadas | `testRecipePortionByServingsAndByWeight`, `testCustomMealTotalsAndStatus` |
| Catálogo | `testBundledCatalogLoadsAndIsValid` (ids únicos, valores válidos, coherencia energía/macros), `testSpanishAndPluralMatching`, `testUnambiguousExactMatch`, `testDescriptorsAreIgnored` |


## 13.2 Sincronización

Automatizado:

- `SharedFolderSyncTests` (núcleo, Windows): dos iPhone simulados con una carpeta compartida. Cubre receta añadida en uno y vista en el otro, añadida desde el segundo iPhone, ediciones sucesivas (decide la causalidad, no el reloj), **ediciones concurrentes** (gana la más reciente, se crea una sola copia "conflicted copy" idéntica en los dos y ambos acaban en el mismo estado), borrado, edición contra borrado (gana la edición), reinstalación, cambios sin conexión, vectores de versión, nombres de archivo de iCloud y formato futuro rechazado.
- `RecipeConflictResolverTests` (núcleo): reglas de quién gana.
- `SharedLibrarySyncTests` (app, simulador): el **motor real con archivos reales**. Dos almacenes SwiftData y dos ids de instalación comparten una carpeta en disco. Cubre la estructura de la carpeta, alta, edición, borrado, conflicto concurrente, idempotencia, archivo corrupto ignorado y que **ningún dato del diario llega a la carpeta**.
- `RecipeRepositoryTests` (app): cada edición incrementa la versión y cada borrado deja una lápida.
- `PrivateBackupTests` (app): copia y restauración completas en un iPhone vacío, separación de perfiles tras restaurar, restaurar dos veces no duplica, la copia no contiene recetas, las carpetas deben ser distintas.

**Requiere dos iPhone con iCloud Drive** (lo que iCloud Drive hace entre dispositivos no se puede automatizar). Plan manual:

| # | Prueba | Pasos | Resultado esperado |
|---|---|---|---|
| S1 | Conectar | Los dos iPhone eligen la carpeta compartida. | *Shared Library: Up to date* e *iPhones using it: 2*; las recetas de cada uno aparecen en el otro. |
| S2 | Añadir desde el segundo iPhone | El padre crea una receta. | Aparece en el otro iPhone en segundos o minutos (o tras *Sync Now*). |
| S3 | Modificar | Uno cambia las raciones de una receta. | El otro ve los nuevos valores por ración. |
| S4 | Conflicto | Ambos en modo avión; editan el título de la misma receta de forma distinta; reconectan. | Ambos acaban con la edición más reciente y una única receta "… (conflicted copy)". |
| S5 | Eliminar | Uno borra una receta (con confirmación). | Desaparece en los dos; los registros del diario que la usaban se conservan. |
| S6 | Sin conexión | Modo avión: crear receta, registrar comida y agua. Reconectar. | Todo funciona sin conexión; la receta llega al otro al reconectar. |
| S7 | Reinstalar | Borrar NutiFit, reinstalar con AltStore, conectar la carpeta y restaurar la copia. | Vuelven las recetas, los perfiles, el diario y el historial. |
| S8 | Privacidad | Registrar comidas en ambos y revisar la carpeta compartida en la app Archivos. | Solo hay `NutiFit Library.json` y `devices/…/*.json` de recetas; ningún iPhone muestra el diario del otro. |
| S9 | Carpeta de copia incorrecta | Elegir la carpeta compartida como carpeta de copia. | NutiFit lo rechaza con un aviso. |

## 13.3 Importación

| Requisito | Pruebas |
|---|---|
| Enlaces de páginas web | `testSchemaOrgRecipeIsExtracted` (JSON-LD con `@graph`, secciones, tiempos ISO 8601, raciones, autor, nutrición de la fuente), `testPageWithoutStructuredDataFallsBackToText`, `testHTMLEntityDecoding` |
| Cookidoo | `testCookidooPageGetsThermomixCategory`, `testCookidooLoginWallIsReportedNotBypassed`, `testThermomixTextIsCategorised` |
| Redes sociales | `testPlatformDetection`, `testURLFromPastedShareText`, `testOfficialOEmbedEndpointsOnly`, `testTikTokCaptionFromOEmbed`, `testYouTubeDescriptionFromPageMetadata`, `testInstagramWithoutAccessIsRestrictedAndOffersManualEntry` |
| TXT | `testTXTWithTwoRecipes`, `testTXTInWindows1252Encoding`, `DocumentImportTests.testTXTImport` (app) |
| PDF | `DocumentImportTests.testPDFImportUsesTextLayer`, `testPDFWithoutTextIsReported` (app, PDFKit) |
| DOCX | `testDOCXWithTwoRecipes` (DOCX real comprimido con Deflate por .NET), `testInvalidDOCXIsRejected`, `InflateTests`, `DocumentImportTests.testDOCXImportWithTwoRecipesOffersBoth` (app) |
| Importaciones incompletas | `testIncompleteImportFlagsMissingFields`, `testPastedTextWithoutRecipeKeepsTextForManualCompletion` (app) |
| Ingredientes desconocidos | `testUnknownIngredientsStayUnlinked`, `testImportedIngredientsAreOnlyLinkedWhenUnambiguous` |
| Duplicados | `DuplicateDetectorTests` (misma URL, título e ingredientes, receta distinta, no se compara consigo misma), `RecipeRepositoryTests.testDuplicateCandidatesAreReportedNotMerged` |
| Parser de ingredientes | `IngredientLineParserTests` (fracciones, Unicode, coma decimal, español, "al gusto", rangos, latas, multiplicadores, opcionales, pizca) |
| Pantalla de revisión | Lógica probada vía `missingFields` y `sourceNutrition` (no se aplica sola). La pantalla en sí se prueba manualmente: importar un enlace → ver campos naranjas → completar → guardar. |

## 13.4 Separación de perfiles (`ProfileSeparationTests`, app, SwiftData en memoria)

| Requisito | Pruebas |
|---|---|
| Diarios | `testDiariesDoNotMix`, `testDiaryEntryKeepsSnapshotWhenRecipeChanges` |
| Historial | `testHistoryDoesNotMix` |
| Agua | `testWaterDoesNotMix` |
| Objetivos y preferencias | `testGoalsAndPreferencesAreIndependent` |
| Favoritos | `testFavoritesAreIndependent` |
| Notificaciones | `testNotificationSettingsAreIndependent`, `NotificationPlannerTests` (núcleo) |
| Cambio de perfil | `testSwitchingProfileResolvesTheOtherProfileOnly`; además la interfaz se reconstruye por completo al cambiar (`.id(profile.id)` en `RootView`) |
| Borrado | `testDeletingAProfileRemovesOnlyItsData`, `testOnlyTwoProfilesAllowed` |

## Otras

- `RecipeFilterTests`: filtros combinados de calorías, proteína, hidratos, grasa, tiempo y tipo de comida; los datos ausentes no cumplen un filtro activo.
- `AggregatorTests`: series diarias, semanas, meses, medias por día registrado, agua, objetivos solo descriptivos.
- `OpenFoodFactsTests`: se descartan productos sin los cuatro valores; kJ→kcal; base por 100 ml para bebidas.
