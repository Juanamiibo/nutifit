# Arquitectura de NutiFit

## 1. Tecnologías y por qué

| Necesidad | Elección | Motivo |
|---|---|---|
| Interfaz | Swift + SwiftUI (iOS 18) | Nativo y accesible por defecto (Dynamic Type, VoiceOver, modo oscuro). |
| Persistencia local | SwiftData | Nativo, integrado con SwiftUI (`@Query`). |
| Biblioteca compartida | Carpeta compartida de **iCloud Drive**, elegida en la app Archivos | Gratis, sin servidor y **sin ninguna capacidad de pago**: el acceso lo concede el usuario al elegir la carpeta (marcador de seguridad). |
| Copia de seguridad privada | Archivo JSON en una carpeta privada elegida por el usuario | Gratis; no depende solo de la copia del dispositivo. |
| Compilación | GitHub Actions (macOS) | No hay Mac. Los runners macOS de GitHub son gratuitos. |
| Instalación | AltStore / SideStore con Apple ID gratuito | Única vía gratuita desde Windows. |
| Gráficos, PDF | Swift Charts, PDFKit | Nativos. |
| DOCX | Lector ZIP + DEFLATE propio | iOS no tiene API pública para ZIP; así se evitan dependencias y se prueba en Windows. |
| Lógica sin interfaz | Paquete Swift `NutiFitCore` | Separa motor nutricional, importación y fusión de la interfaz y la persistencia, y permite probarlos en Windows. |

No hay dependencias de terceros ni claves de API.

## 2. Decisiones ante las restricciones (sin Mac, sin pagar)

1. **CloudKit/CKShare exige la cuenta de pago** (las apps firmadas con Apple ID gratuito no pueden usar iCloud ni notificaciones push). Por eso la biblioteca usa una carpeta de iCloud Drive compartida desde la app Archivos, que cualquier app puede usar sin permisos especiales. La versión CloudKit queda en git (`cloudkit-version`).
2. **Biblioteca compartida por defecto.** No hay propietario ni invitaciones en la app: ambos iPhone apuntan a la misma carpeta.
3. **Dos iPhone escribiendo a la vez.** Cada iPhone escribe solo en su subcarpeta `devices/<id>/`; nunca hay dos escritores para el mismo archivo, así que iCloud Drive no genera conflictos propios. La fusión se hace en la app con **vectores de versión** (sección 7).
4. **Copia de seguridad privada.** No hay replicación automática a iCloud sin la cuenta de pago, así que se escribe un archivo de copia en una carpeta privada al salir de la app, con restauración que no sobrescribe nada. La app impide que esa carpeta esté dentro de la compartida.
5. **Notificaciones**: locales (no requieren capacidades de pago). Solo se programan para el perfil activo del iPhone.
6. **Redes sociales y Cookidoo**: solo contenido público (oEmbed y metadatos). Si no basta, se avisa y se ofrece pegar el texto o introducir la receta a mano.
7. **Volumen y masa**: solo con densidad conocida; el resultado se marca *Estimated*.

## 3. Capas

```mermaid
flowchart TB
  UI["SwiftUI · Features, DesignSystem"] --> Repo["Repositorios"]
  UI --> Services["Servicios · importación, Open Food Facts, notificaciones, errores, copia de seguridad"]
  Repo --> SD[("SwiftData · Private.store + Library.store")]
  Repo --> Lib["SharedLibraryService (MainActor)"]
  Lib --> Engine["SharedLibrarySyncEngine (actor)"]
  Engine --> Folder[("Carpeta compartida de iCloud Drive")]
  Services --> Backup[("Carpeta privada de copia")]
  UI --> Core["NutiFitCore · nutrición, importación, LibrarySyncPlanner, duplicados"]
  Engine --> Core
```

- **Interfaz**: solo presenta y llama a repositorios y servicios.
- **Lógica de negocio** (`NutiFitCore`): pura, determinista y probada en Windows.
- **Persistencia**: modelos y repositorios, los únicos que escriben en los almacenes.
- **Sincronización** (`Sync/`): solo conoce `Recipe` y `RecipeTombstone`; no puede leer datos privados.
- **Errores**: `AppError` + `ErrorCenter` (alerta única con mensajes en inglés, más registro con `os.Logger`).

## 4. Datos

### Almacén privado (`Private.store`): nunca sale del iPhone salvo en la copia de seguridad

| Modelo | Contenido | Ámbito |
|---|---|---|
| `Profile` | nombre, objetivo, objetivos diarios opcionales, agua, preferencias, alimentos que no gustan, notificaciones | perfil |
| `DiaryEntry` | comida, cantidad + unidad, kcal/P/C/G como **instantánea**, estado, elemento original | perfil |
| `WaterEntry` | ml y fecha | perfil |
| `CustomMeal`, `FavoriteRecipe`, `CreatorProfile` | comidas personalizadas, favoritos, creadores | perfil |
| `CustomFood` | alimentos con valores introducidos por el usuario | dispositivo |

Todas las consultas filtran por `profileID`. Borrar un perfil borra todo lo suyo.

### Almacén de biblioteca (`Library.store`)

| Modelo | Contenido |
|---|---|
| `Recipe` | `RecipeContent` en JSON + **vector de versión**, fecha y dispositivo de la última edición + columnas para listas y filtros |
| `RecipeTombstone` | versión de borrado de una receta, para propagar el borrado e impedir que una copia antigua la resucite |
| `CachedFood` | productos de Open Food Facts para uso sin conexión |

`RecipeContent` es **el formato interno único** de cualquier receta, venga de donde venga.

### Carpeta compartida

```
NutiFit Recipes/
  NutiFit Library.json                 marcador
  devices/<id de instalación>/<id de receta>.json   (LibraryRecipeFile → RecipeVersion)
```

## 5. Motor nutricional

- Valores **por 100 g o 100 ml**: `valor = por100 × cantidad / 100`.
- Unidades exactas: g, kg, mg, oz, lb, ml, cl, dl, l, cucharadita (5 ml) y cucharada (15 ml). Aproximadas: taza (240 ml), piezas, lonchas, dientes, pizcas y raciones (requieren datos del alimento).
- **Nunca** se asume 1 ml = 1 g: volumen ↔ masa solo con densidad o con una medida doméstica del alimento, y se marca *Estimated*.
- Crudo y cocinado son alimentos distintos; los nombres ambiguos no se eligen automáticamente.
- Estados: **Complete**, **Estimated** (hay conversiones aproximadas) y **Partial** (faltan datos; el total es un mínimo y se indica qué ingrediente revisar).
- Redondeo solo al mostrar (kcal enteras, gramos con un decimal) y siempre después de sumar.
- Valores manuales de receta: se conservan hasta pulsar *Recalculate*.
- El diario guarda instantáneas: editar una receta no cambia el historial.

## 6. Importación

Enlace (web/blog/Cookidoo → schema.org JSON-LD; YouTube/TikTok → oEmbed oficial + metadatos públicos; Instagram → metadatos públicos), documentos (TXT, PDF con PDFKit, DOCX) y texto pegado → `RecipeDraft` → solo se enlazan los alimentos cuya coincidencia es única → pantalla de revisión (campos no encontrados en naranja) → comprobación de duplicados → guardar. Nunca se guarda sin confirmar.

## 7. Sincronización de la biblioteca

**Vectores de versión.** Cada receta lleva un contador por iPhone: `{hijo: 3, padre: 1}`. Cada edición incrementa el contador del iPhone que edita. Comparando vectores se sabe si una versión desciende de otra o si fueron **concurrentes** (editadas por separado), sin fiarse de los relojes.

**Fusión** (`LibraryMerge`, `LibrarySyncPlanner` en NutiFitCore):

1. Para cada receta se reúnen la versión local y las de todas las subcarpetas `devices/*`.
2. Si una versión desciende de todas las demás, gana.
3. Si hay versiones concurrentes: una edición gana a un borrado; entre ediciones gana la más reciente (empate → id del iPhone). Las demás ediciones se conservan como recetas "… (conflicted copy)", con un id derivado de la versión perdedora, así **los dos iPhone crean la misma copia** y no se duplica.
4. El resultado se aplica en local, y se escribe en la subcarpeta propia solo si no está ya en la carpeta.

Es determinista: los dos iPhone llegan al mismo estado y dejan de escribir; las pruebas simulan dos iPhone y lo comprueban.

**E/S** (`SharedLibrarySyncEngine`): lectura y escritura con `NSFileCoordinator` (necesario con iCloud Drive). Los archivos aún no descargados (marcadores `.icloud` o estado *notDownloaded*) se piden a iCloud y se leen en la pasada siguiente. Los archivos ilegibles se ignoran sin bloquear la sincronización.

**Cuándo**: al abrir la app, cada 30 s mientras está abierta, 1,5 s después de cada cambio, al salir y con *Sync Now*.

## 8. Diseño

Estilo inspirado en Salud: fondo agrupado, tarjetas redondeadas, colores por nutriente que se adaptan al modo oscuro, etiquetas de VoiceOver en anillos, barras y gráficos. Los objetivos se muestran como referencia, sin colores de alarma ni recomendaciones.

## 9. Limitaciones

- La app no se ha compilado todavía: lo hará GitHub Actions en la primera ejecución.
- Con un Apple ID gratuito la firma caduca cada 7 días (AltStore/SideStore la renuevan) y hay como máximo 3 apps instaladas así por iPhone.
- La sincronización depende de que iCloud Drive mueva los archivos (normalmente de segundos a un par de minutos).
- Sin escáner de códigos de barras, sin extensión de "Compartir" y sin OCR de PDF escaneados.
