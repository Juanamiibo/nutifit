# Arquitectura de NutiFit

## 1. Tecnologías elegidas y por qué

| Necesidad | Elección | Motivo |
|---|---|---|
| Lenguaje e interfaz | Swift + SwiftUI (iOS 18) | Nativo, accesible por defecto (Dynamic Type, VoiceOver, modo oscuro), API `Tab` moderna. |
| Persistencia local | SwiftData | Nativo, integrado con SwiftUI (`@Query`), y sabe replicar automáticamente a la base de datos **privada** de CloudKit. |
| Biblioteca compartida | CloudKit + **CKSyncEngine** + **CKShare** de zona | SwiftData **no admite** compartir entre Apple ID distintos (CKShare). CKSyncEngine (iOS 17+) es la API de Apple para sincronizar zonas propias, incluida la base de datos *shared*. |
| Gráficos | Swift Charts | Nativo, con accesibilidad. |
| Datos externos | Open Food Facts (HTTP, sin clave) | Base de datos abierta de productos envasados. Solo bajo demanda. |
| PDF | PDFKit | Nativo. |
| DOCX | Lector ZIP + DEFLATE propio (≈300 líneas, probado) | iOS no tiene API pública para descomprimir ZIP. Así se evita una dependencia externa y se puede probar en cualquier plataforma. |
| Lógica sin interfaz | Paquete Swift `NutiFitCore` | Separa el motor nutricional, la importación y la resolución de conflictos de la interfaz y de la persistencia, y permite ejecutar las pruebas fuera de Xcode. |

No hay dependencias de terceros.

## 2. Conflictos detectados en los requisitos y cómo se han resuelto

1. **"Biblioteca compartida con CKShare" vs "preferencia por SwiftData".** SwiftData solo sincroniza con la base de datos privada del propio usuario. Solución híbrida: SwiftData para todo lo local; la biblioteca se sincroniza con CKSyncEngine en una zona propia compartida con un CKShare de zona.
2. **"No sincronizar diarios" vs "copias de seguridad automáticas en iCloud".** Se interpreta como *no compartir*: los datos privados se replican solo a la base de datos **privada del Apple ID de cada persona** (nadie más puede leerla) y nunca a la zona compartida. Se puede desactivar en *Profile → Backup of Private Data*.
3. **Separación física.** Para que sea imposible que un diario acabe en la biblioteca, se usan **dos almacenes SwiftData** y **dos contenedores de CloudKit**:
   - `iCloud.<id>`: solo datos privados (replicación de SwiftData).
   - `iCloud.<id>.library`: solo registros `Recipe`.
4. **Dos perfiles y dos iPhone.** Cada iPhone guarda los perfiles creados en él. Lo habitual es un perfil por iPhone (cada uno con su Apple ID), pero se pueden tener los dos perfiles en el mismo iPhone. Las notificaciones solo se programan para el **perfil activo** del iPhone, para no recibir los avisos del otro.
5. **Redes sociales.** Instagram no ofrece acceso público al texto de las publicaciones (su oEmbed exige un token de Meta). TikTok y YouTube tienen oEmbed público. NutiFit solo usa lo que las plataformas publican sin iniciar sesión (oEmbed y metadatos públicos de la página) y, si no basta, ofrece **pegar el texto** copiado desde la app o introducirla manualmente. No hay técnicas para saltarse restricciones.
6. **Cookidoo.** No hay API pública. Se leen los datos estructurados (schema.org) si la página es pública; si exige suscripción, se informa y se ofrece importar el PDF exportado o pegar el texto.
7. **Volumen y masa.** Solo se convierte con una densidad conocida (del catálogo, del alimento o introducida por el usuario). El resultado se marca como *Estimated*.
8. **Cuenta gratuita de desarrollador.** No permite iCloud. Hay un modo de compilación "solo local" (ver INSTALACION.md).
9. **Resumen diario por notificación.** Una notificación local no puede calcular datos en el futuro: el resumen de hoy se reprograma con los totales actuales cada vez que se registra algo o se abre la app; los días siguientes muestran un texto genérico.

## 3. Capas

```mermaid
flowchart TB
  UI["SwiftUI · Features/*, DesignSystem/*"] --> Repo["Repositorios · Persistence/Repositories.swift"]
  UI --> Services["Servicios · importación, Open Food Facts, notificaciones, errores"]
  Repo --> SD[("SwiftData")]
  Repo --> SyncSvc["LibrarySyncService (MainActor)"]
  SyncSvc --> Engine["LibrarySyncEngine (actor, CKSyncEngine)"]
  Engine --> CKLib[("CloudKit · iCloud.id.library")]
  SD -- "Private.store (replicación SwiftData)" --> CKPriv[("CloudKit · iCloud.id (privada)")]
  UI --> Core["NutiFitCore · motor nutricional, parsers, duplicados, conflictos"]
  Services --> Core
  Repo --> Core
```

- **Interfaz** (`Features`, `DesignSystem`): solo presenta y llama a repositorios y servicios.
- **Lógica de negocio** (`NutiFitCore`): pura, determinista, sin dependencias de UIKit, SwiftData ni CloudKit.
- **Persistencia** (`Persistence`): modelos SwiftData y repositorios, los únicos que escriben en los almacenes.
- **Sincronización** (`Sync`): separada de los datos privados; solo conoce el modelo `Recipe`.
- **Errores**: todos pasan por `AppError` + `ErrorCenter` (alerta única, mensajes en inglés, registro con `os.Logger`).

## 4. Modelo de datos

### Almacén privado (`Private.store` → `iCloud.<id>` base de datos privada)

| Modelo | Campos principales | Ámbito |
|---|---|---|
| `Profile` | nombre, objetivo (Muscle Gain/Maintenance/Weight Loss), objetivos diarios opcionales (kcal, P, C, G), agua (activado, objetivo), preferencias, alimentos que no gustan, ajustes de notificación | perfil |
| `DiaryEntry` | `profileID`, día, fecha y hora, comida, nombre, cantidad + unidad, kcal/P/C/G **instantánea**, estado (Complete/Estimated/Partial), elemento original en JSON | perfil |
| `WaterEntry` | `profileID`, fecha, ml | perfil |
| `CustomMeal` | `profileID`, nombre, componentes (alimentos/recetas + cantidades) | perfil |
| `FavoriteRecipe` | `profileID`, `recipeID` | perfil |
| `CreatorProfile` | `profileID`, nombre, plataforma, usuario, enlace, notas | perfil |
| `CustomFood` | alimento con valores por 100 g/ml introducidos por el usuario | dispositivo |

Todas las consultas filtran por `profileID`. Borrar un perfil borra todos sus objetos uno a uno, para que el borrado llegue también a iCloud.

### Almacén de biblioteca (`Library.store`, local; sincronizado por CKSyncEngine)

| Modelo | Campos |
|---|---|
| `Recipe` | `id`, `contentData` (JSON de `RecipeContent`), columnas cacheadas para listas/filtros (kcal y macros por ración, tiempo, categorías, tipos de comida, texto de búsqueda), metadatos de sincronización (zona, propietario, *system fields* del registro, `needsUpload`) |
| `CachedFood` | productos de Open Food Facts guardados para usarlos sin conexión |

`RecipeContent` (en `NutiFitCore`) es **el formato interno único** de cualquier receta, venga de donde venga: título, descripción, ingredientes (`RecipeIngredient` con texto original, cantidad, unidad, alimento enlazado con su nutrición, valores manuales, exclusión, nota), pasos, raciones, tiempo, categorías, tipos de comida, fuente, modo de nutrición (calculada / manual) y peso final opcional.

### Registro de CloudKit

Tipo `Recipe`, nombre del registro = UUID de la receta, zona `RecipeLibrary`:

- `payload` (**cifrado de extremo a extremo**, `encryptedValues`): JSON de `RecipeSyncPayload` = contenido + fecha de última edición + id anónimo de instalación.
- `title` (cifrado).
- `schemaVersion`.

## 5. Motor nutricional (`NutiFitCore/Nutrition`)

- Valores almacenados **por 100 g o 100 ml**. `valor = por100 × cantidad / 100`.
- Unidades: g, kg, mg, oz, lb (exactas); ml, cl, dl, l, cucharadita (5 ml), cucharada (15 ml) (exactas); taza (240 ml, **aproximada**); pieza, loncha, diente, pizca, ración (requieren datos del alimento).
- **Nunca** se asume 1 ml = 1 g. Volumen ↔ masa solo con densidad del alimento o con una medida doméstica del catálogo (p. ej. "1 cucharada de miel = 21 g"); el resultado es *Estimated*.
- Piezas: peso típico del catálogo (p. ej. huevo grande 50 g) → *Estimated*. Sin peso típico → se pide al usuario.
- Crudo y cocinado son **alimentos distintos** en el catálogo; nunca se mezclan. Si un nombre es ambiguo ("rice", "chicken"), no se elige automáticamente.
- Estados:
  - **Complete**: todos los ingredientes tienen datos y solo conversiones exactas.
  - **Estimated**: hay conversiones aproximadas (densidad, peso típico, taza).
  - **Partial**: falta información de algún ingrediente; el total es un **mínimo** y se indica qué ingrediente revisar.
- Redondeo solo al mostrar: kcal a enteros, gramos a un decimal, "half away from zero", después de sumar.
- Valores manuales de receta: se guardan por ración y se conservan al editar ingredientes hasta pulsar *Recalculate*.
- El diario guarda una **instantánea** de los valores: editar una receta no cambia el historial.
- No hay IA ni valores inventados: si falta un dato, el resultado es *Partial*.

## 6. Importación (`NutiFitCore/Import` + `Services/RecipeImportService`)

```mermaid
flowchart LR
  L[Enlace] --> C{Plataforma}
  C -->|Web / blog / Cookidoo| H[HTML → schema.org JSON-LD] --> D
  H -.sin datos estructurados.-> T
  C -->|YouTube / TikTok| O[oEmbed oficial + metadatos públicos] --> T
  C -->|Instagram| M[Metadatos públicos] --> T
  F[TXT / PDF / DOCX] --> T[Parser de texto: secciones, ingredientes, raciones, tiempo]
  P[Texto pegado] --> T
  T --> D[RecipeDraft]
  D --> K[Enlazar solo coincidencias únicas del catálogo]
  K --> R[Pantalla de revisión → duplicados → guardar]
```

- El parser entiende inglés y español ("200 g de harina", "3 dientes de ajo", "sal al gusto", "Para 4 personas", "Preparación").
- Rangos ("1–2 cucharadas") y "al gusto" **no** se convierten en números: quedan pendientes con una nota.
- Un documento con varias recetas ofrece elegir cuál importar.
- La revisión marca en naranja los campos no encontrados. Si la fuente publica nutrición, se ofrece "Use These Values", nunca se aplica sola.
- Duplicados: misma URL de origen (normalizada) o título e ingredientes similares (Jaccard). Se muestran las recetas parecidas con *Save Anyway* / *Cancel Import*. Nunca se fusiona.

## 7. Sincronización y privacidad (`Sync/`)

- **Propietario**: zona `RecipeLibrary` en su base de datos privada del contenedor de biblioteca + `CKShare(recordZoneID:)` con `publicPermission = .none` (solo invitados). Todas las recetas presentes y futuras de la zona quedan compartidas.
- **Participante**: tras aceptar, la zona aparece en su base de datos *shared*. Un segundo `CKSyncEngine` la sincroniza. Las recetas nuevas se crean en la zona activa (la compartida).
- **Sin conexión**: todo funciona en local. CKSyncEngine guarda su cola de cambios pendientes en disco (`Application Support/NutiFit/Sync/*.json`) y la envía al volver la conexión. Además `Recipe.needsUpload` vuelve a encolar cambios al arrancar.
- **Conflictos** (`RecipeConflictResolver`): si los dos iPhone editan la misma receta sin conexión, gana la edición más reciente (empate → id de instalación, determinista en ambos iPhone) y **la versión perdedora se guarda como receta aparte** "… (conflicted copy)". No se pierde nada.
- **Borrado mientras se edita en el otro iPhone**: gana la edición (la receta se recrea) para no perder trabajo.
- **Cambio de cuenta de iCloud**: las recetas compartidas por otra cuenta se eliminan del dispositivo; las propias se conservan y se vuelven a subir a la nueva cuenta.
- **Dejar de compartir / abandonar**: las recetas de la zona compartida se eliminan del iPhone del participante; el propietario las conserva.

## 8. Diseño e interfaz

- Estilo inspirado en Salud: fondo agrupado, tarjetas redondeadas, colores por nutriente (energía naranja, proteína azul, hidratos verde, grasa morado, agua cian), colores del sistema que se adaptan al modo oscuro.
- Accesibilidad: tipografías dinámicas del sistema, etiquetas y valores de VoiceOver en anillos, barras y gráficos, objetivos táctiles de 44 pt.
- Los objetivos se muestran como referencia ("X of Y kcal", "to target"/"above target") sin colores de alarma ni recomendaciones. Hay un aviso fijo de que no son consejo médico.

## 9. Limitaciones conocidas y mejoras posibles

- La app no se ha compilado todavía (ver README).
- Sin escáner de códigos de barras (la API de Open Food Facts ya lo admite en el núcleo: `OpenFoodFacts.productURL(barcode:)`).
- Sin extensión de "Compartir" de iOS (para enviar enlaces desde Instagram/TikTok directamente a NutiFit); de momento se pega el enlace o el texto.
- PDF escaneados (sin texto): se informa; no hay OCR.
- El catálogo local tiene ~70 alimentos básicos; el resto se obtiene de Open Food Facts o se crea como alimento propio.
