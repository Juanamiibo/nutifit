# Pruebas

## Resumen

| Conjunto | Pruebas | Estado | Dónde se ejecuta |
|---|---|---|---|
| `NutiFitCoreTests` (paquete) | 98 | **Ejecutadas: 98 superadas, 0 fallos** (Swift 6.4.3, Windows x86_64) | `swift test` en cualquier plataforma, o ⌘U en Xcode |
| `NutiFitTests` (app) | 25 | **Escritas, no ejecutadas** (requieren Xcode y simulador iOS) | ⌘U en Xcode |
| Sincronización entre dispositivos | Plan manual (abajo) | **No ejecutado** | Dos iPhone, dos Apple ID, cuenta de desarrollador de pago |

Durante el desarrollo, las pruebas del núcleo encontraron y permitieron corregir errores reales: una expresión regular no válida en ICU que vaciaba el texto de las páginas web, un paso de receta ("cocinar 2 minutos") que se leía como tiempo de preparación y un nombre de sitio mal asignado.

## Cómo ejecutarlas

```bash
# Núcleo, sin Xcode
cd Packages/NutiFitCore
swift test

# Todo, en el Mac
xcodebuild test -project NutiFit.xcodeproj -scheme NutiFit -destination 'platform=iOS Simulator,name=iPhone 16'
```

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

## 13.2 Sincronización iCloud

Automatizado (sin cuenta de iCloud):

- `RecipeConflictResolverTests`: gana la edición más reciente y la otra se conserva como copia; empate determinista en ambos iPhone; contenido idéntico no es conflicto; el registro se codifica sin pérdidas.
- `RecipeRecordMappingTests` (app): *system fields* de `CKRecord`, lectura del campo cifrado `payload`, mapeo de zonas propias y compartidas.
- `RecipeRepositoryTests` (app): crear/editar/borrar encola los cambios de sincronización correctos.

**Requiere dos Apple ID, cuenta de desarrollador de pago, contenedores configurados y dos dispositivos (o un dispositivo y un simulador con otra cuenta).** Plan manual:

| # | Prueba | Pasos | Resultado esperado |
|---|---|---|---|
| S1 | Compartir | Propietario: *Share Recipe Library…* → invitar. Participante: abrir enlace. | Participante ve todas las recetas del propietario; estado *Shared by …*. |
| S2 | Añadir desde el segundo iPhone | Participante crea una receta. | Aparece en el propietario en segundos (o tras *Sync Now*). |
| S3 | Modificar receta compartida | Propietario cambia raciones de una receta. | El participante ve los valores nuevos por ración. |
| S4 | Conflicto | Ambos en modo avión; editan el título de la misma receta de forma distinta; reconectan. | Ambos acaban con la versión editada más tarde y una receta "… (conflicted copy)" con la otra. |
| S5 | Eliminar receta compartida | Participante borra (confirma). | Desaparece en los dos; los registros del diario que la usaban se conservan. |
| S6 | Sin conexión | Modo avión: crear receta, registrar comida, agua. Reconectar. | Todo funciona offline; la receta llega al otro iPhone al reconectar. |
| S7 | Reinstalar | Borrar la app del participante y reinstalar. | Perfil, diario e historial vuelven (copia de seguridad activada); la biblioteca compartida se reconecta sola. |
| S8 | Privacidad | Registrar comidas en ambos. | Ningún iPhone muestra el diario del otro; en CloudKit Console el contenedor `.library` solo contiene registros `Recipe`. |
| S9 | Abandonar | Participante: *Leave Shared Library*. | Las recetas compartidas desaparecen de su iPhone; el propietario las conserva. |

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
