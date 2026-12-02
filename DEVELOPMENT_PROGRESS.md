# NutriFit: progreso del desarrollo

Última actualización: 2026-12-01

Estados: ✅ completada (todos sus criterios verificados) · 🟡 implementada, verificación pendiente · ⏳ no iniciada

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Fundamentos y almacenamiento local | ✅ Completada (CI run 46745946071) |
| 2 | Biblioteca de recetas | ✅ Completada, versión básica (CI run 46751399989) |
| 3 | Motor nutricional | ✅ Completada, versión básica (CI run 46933386517) |
| 4 | Diario alimentario | ⏳ |
| 5 | Perfiles independientes | ⏳ |
| 6 | Historial y visualización | ⏳ |
| 7 | Importación de recetas | ⏳ |
| 8 | Agua y notificaciones | ⏳ |
| 9 | Biblioteca compartida (carpeta de iCloud Drive) y copias de seguridad | ⏳ |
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

## Decisiones del usuario

| Fecha | Decisión |
|---|---|
| 2026-12-01 | **Sin cuenta de Apple Developer de pago.** La biblioteca compartida será una carpeta compartida de iCloud Drive y la instalación se hará con AltStore/SideStore (firma de 7 días renovable). Ver [docs/ARCHITECTURE.md §5](docs/ARCHITECTURE.md#5-biblioteca-compartida-e-icloud-diseño-para-la-fase-9). |
| 2026-12-01 | **GitHub**: mismo repositorio (`Juanamiibo/nutifit`). La rama del intento anterior pasa a llamarse `intento-1-fallido`; este desarrollo va en la rama `intento-2`. |

## Errores conocidos

- Ninguno detectado en el código verificado. La capa SwiftData y la interfaz no se han compilado aún (ver Pruebas).

## Funcionalidades pendientes

Todo lo correspondiente a las fases 4 a 10, y las limitaciones de la Fase 2 indicadas arriba.
