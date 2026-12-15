# NutriFit: análisis y arquitectura

Documento de referencia técnica. El código y los comentarios están en inglés; la interfaz de la app, también. Esta documentación está en español.

---

## 1. Análisis de requisitos

### Lo que define la arquitectura

| Requisito | Consecuencia técnica |
|---|---|
| iPhone, iOS 18+, uso privado, sin servidor | App nativa SwiftUI. Todo se guarda en el dispositivo; iCloud es el único servicio remoto. |
| Funciona sin conexión | Almacenamiento local como fuente de verdad (*local-first*). La red solo se usa para Open Food Facts, importar desde enlaces y sincronizar. |
| Dos perfiles con datos privados totalmente separados | Los datos personales llevan el identificador de su perfil y solo se acceden mediante repositorios limitados a un perfil. |
| Biblioteca de recetas compartida entre **dos cuentas Apple distintas** | La biblioteca va en un almacén independiente de los datos personales, para que el mecanismo de compartición no pueda tocarlos nunca. |
| Motor nutricional preciso y transparente | Lógica pura, sin interfaz ni base de datos, probada exhaustivamente con casos conocidos. |
| Desarrollo incremental y verificable | Separar la lógica en módulos que se puedan probar sin la interfaz. |

### Restricción del entorno de desarrollo

El desarrollo se hace en **Windows, sin Mac**. Esto condiciona la forma de verificar:

- La lógica pura (`NutriFitCore`) se compila y se prueba **en este PC** con el toolchain de Swift para Windows.
- SwiftData, SwiftUI, CloudKit y el simulador de iOS solo existen en macOS. La app y la capa de datos se compilan y se prueban en un **Mac en la nube (GitHub Actions)** mediante [.github/workflows/ci.yml](../.github/workflows/ci.yml).
- Nada que dependa de iCloud entre dos cuentas, de notificaciones reales o de un iPhone físico se puede probar automáticamente; se documentará un plan de pruebas manuales para esas partes.

---

## 2. Tecnologías

Todo es tecnología de Apple; **sin dependencias externas**.

| Necesidad | Tecnología | Motivo |
|---|---|---|
| Lenguaje | Swift 6 (modo de lenguaje 6, concurrencia estricta) | Seguridad de datos entre hilos comprobada por el compilador. |
| Interfaz | SwiftUI (iOS 18: `Tab`, `@Observable`, `@Query`) | Nativa, modo claro/oscuro automático, estilo coherente con Apple Health. |
| Persistencia local | SwiftData | Ver sección 4. |
| Gráficos (Fase 6) | Swift Charts | Nativo, accesible, sin dependencias. |
| Notificaciones (Fase 8) | UserNotifications (notificaciones locales) | No requieren servidor ni push. |
| Red (Fases 3 y 7) | URLSession | Open Food Facts y páginas de recetas. |
| PDF (Fase 7) | PDFKit | Extracción de texto nativa. |
| Biblioteca compartida (Fase 9) | Carpeta compartida de iCloud Drive + `NSFileCoordinator` | Gratis, sin cuenta de pago. Ver sección 5. |
| Pruebas | Swift Testing (lógica y datos), XCTest/XCUITest (interfaz) | Swift Testing funciona igual en Windows y en macOS. |

---

## 3. Estructura y capas

```
NutriFit.xcodeproj          Proyecto Xcode (app + pruebas de interfaz)
Config/                     xcconfig: bundle id, equipo de firma, versión
NutriFit/                   App (solo interfaz)
  App/                      Arranque, apertura de la base de datos, error de arranque
  Navigation/               Raíz (configuración inicial o pestañas) y las 4 pestañas
  DesignSystem/             Componentes reutilizables (alerta de errores, estados vacíos)
  Features/<Pestaña>/       Pantallas de cada función
NutriFitUITests/            Pruebas de interfaz en el simulador
Packages/NutriFitKit/       Todo lo que no es interfaz
  Sources/NutriFitCore/     Swift + Foundation puro (se prueba en Windows)
  Sources/NutriFitData/     Modelos SwiftData, almacenes y repositorios
  Tests/                    Pruebas de ambos módulos
```

Dependencias en un solo sentido:

```
App (SwiftUI)  ──►  NutriFitData (SwiftData)  ──►  NutriFitCore (Foundation)
      └──────────────────────────────────────────►
```

- **NutriFitCore**: valores del dominio (`Nutrients`, `MealType`, `DayKey`), reglas de validación, errores (`NutriFitError`) y la sesión del perfil activo. En fases posteriores: motor nutricional, conversión de unidades, catálogo local, analizadores de importación, detección de duplicados y resolución de conflictos.
- **NutriFitData**: modelos persistentes y *stores* (repositorios) con todas las operaciones de lectura/escritura. Las vistas no escriben en la base de datos directamente: llaman a un store, que valida, guarda y convierte cualquier fallo en `NutriFitError`.
- **App**: vistas SwiftUI. Leen con `@Query` cuando basta y escriben siempre a través de los stores.

**Por qué no un MVVM completo**: SwiftUI + `@Query` + `@Observable` ya cubren lo que haría una capa de *ViewModels* por pantalla. Se añadirá un modelo observable solo en pantallas con estado complejo (por ejemplo, la revisión de una receta importada). Menos capas, menos código duplicado.

### Gestión de errores

- Toda operación que puede fallar lanza `NutriFitError` con mensaje en inglés para el usuario y detalles técnicos aparte.
- Si una escritura falla, el store hace `rollback()`: los objetos en memoria vuelven a coincidir con lo guardado.
- Las vistas muestran el error con un modificador común (`.errorAlert`).
- Si la base de datos no se puede abrir al arrancar, la app muestra una pantalla de error **y no borra ni recrea nada**.

---

## 4. Almacenamiento local

### Elección: SwiftData

| Opción | Ventajas | Inconvenientes | Decisión |
|---|---|---|---|
| **SwiftData** | Nativo, integrado con SwiftUI (`@Query`), migraciones ligeras, poco código | API más joven; la sincronización CloudKit integrada solo cubre la base privada | **Elegido** |
| Core Data | Muy maduro; `NSPersistentCloudKitContainer` admite compartir | Mucho más código; mezclarlo con SwiftUI es más verboso | Descartado |
| SQLite / GRDB | Control total | Dependencia externa o mucho código propio | Descartado |
| Archivos JSON | Simple | Sin consultas, sin integridad, escala mal con el historial | Descartado |

### Dos almacenes separados

Un único `ModelContainer` con **dos archivos SQLite**:

| Archivo | Modelos | ¿Se comparte? |
|---|---|---|
| `Library.store` | `Recipe` (y en Fase 2/3: ingredientes, etc.) | Sí, con la otra cuenta, mediante la carpeta compartida (Fase 9) |
| `Private.store` | `Profile`, `DiaryEntry`, `WaterEntry`, `PlannedMeal`, `ShoppingCheck` (y después objetivos, preferencias, notificaciones) | **Nunca** |

Están en `Application Support/NutriFit/` dentro de la app. Nota verificada en CI: SwiftData crea las *tablas* de todos los modelos en ambos archivos, pero las *filas* solo se guardan en el archivo de su configuración; una prueba lo comprueba contando filas con SQLite. La sincronización automática de SwiftData con CloudKit está **desactivada explícitamente** (`cloudKitDatabase: .none`) para que nunca se suba nada sin un diseño deliberado.

### Decisiones de modelado

- **Identificadores `UUID` propios** en cada modelo: estables entre dispositivos (necesario para sincronizar).
- **Valores por defecto en todas las propiedades y sin restricciones `unique`**: es lo que exige CloudKit; no se usa ahora, pero deja abierta esa opción sin rehacer el modelo.
- **Días como `DayKey` (entero `yyyymmdd`)**: una comida pertenece a un *día*, no a un instante. No cambia de día si el iPhone cambia de zona horaria, y las semanas y los meses son consultas por rango.
- **Las entradas del diario guardan una copia de los nutrientes** en el momento de registrarlas. Si el otro usuario edita o borra una receta compartida, el historial pasado no cambia.
- **Enumeraciones guardadas como texto** (`mealTypeRaw`): los predicados de SwiftData sobre enumeraciones no son fiables.
- **Precisión completa (`Double`)**: el redondeo es solo de presentación.
- **Esquema**: hasta la primera instalación real el esquema puede cambiar libremente. Al instalar en los iPhone se congelará como `SchemaV1` (`VersionedSchema`) y los cambios posteriores irán con un plan de migración.

---

## 5. Biblioteca compartida e iCloud (diseño para la Fase 9)

### Decisión (2026-12-01): sin cuenta de pago

CloudKit (y por tanto `CKShare`) **solo funciona con una cuenta de pago del Apple Developer Program**. Se ha decidido **no pagar** de momento. Por eso:

- **La biblioteca compartida será una carpeta compartida de iCloud Drive.** iCloud Drive permite compartir una carpeta entre dos Apple ID distintos (desde la app Archivos, «Compartir carpeta»). Es gratis (cabe en los 5 GB gratuitos) y la app no necesita ningún permiso especial: el usuario elige la carpeta una vez con el selector de documentos del sistema y la app guarda un *bookmark* con acceso de seguridad para volver a abrirla.
- **La instalación será con AltStore/SideStore** y un Apple ID gratuito, compilando la app en GitHub Actions. Limitación: la firma caduca a los 7 días y AltStore la renueva (los datos no se pierden).
- La app no tendrá ningún permiso de iCloud/CloudKit. Si algún día se paga la cuenta, el modelo de datos ya es compatible con CloudKit.

Compartir entre **dos cuentas Apple distintas** no es lo mismo que sincronizar los dispositivos de una misma cuenta: los datos privados nunca se escriben en la carpeta compartida.

### Diseño

1. **Fuente de verdad local**: cada iPhone trabaja siempre contra su `Library.store`. La app funciona igual sin conexión o sin carpeta configurada.
2. **Formato en la carpeta**: un archivo JSON por receta (`recipes/<uuid>.json`) más sus imágenes. Un archivo por receta hace que dos usuarios que editan recetas distintas nunca choquen.
3. **Exportar**: cada cambio local marca la receta como pendiente (`syncState`) y se escribe en la carpeta con `NSFileCoordinator`. Si no hay conexión, iCloud Drive guarda el archivo y lo sube al volver; si la carpeta no está accesible, la marca de pendiente se conserva y se reintenta (cola offline).
4. **Importar**: al abrir la app, al volver a primer plano y al detectar cambios en la carpeta (`NSMetadataQuery`/`NSFilePresenter`), se leen los archivos nuevos o modificados y se aplican al almacén local.
5. **Borrados**: se escribe una «lápida» (`deleted: true`) en lugar de borrar el archivo, para que el otro iPhone sepa que debe borrar y no recree la receta.
6. `Private.store` **no participa**. El código de sincronización solo conoce los modelos de la biblioteca.

### Conflictos

Cada receta lleva un **vector de versiones** (un contador por dispositivo) y la fecha de modificación de cada campo.

- Si una versión contiene a la otra, se aplica la más reciente.
- Si las dos cambiaron en paralelo y tocaron **campos distintos**, se fusionan automáticamente.
- Si las dos cambiaron **el mismo campo**, no se sobrescribe en silencio: se conservan ambas versiones y la app pide al usuario que elija.
- Borrado frente a edición: gana la edición y se avisa (no se pierde trabajo).
- Si iCloud Drive crea versiones en conflicto del mismo archivo (`NSFileVersion`), se leen todas y pasan por las mismas reglas.

La lógica de fusión irá en `NutriFitCore`, así que se probará en Windows con casos simulados de dos dispositivos.

### Limitaciones conocidas

- iCloud Drive sincroniza archivos, no registros: los cambios pueden tardar desde segundos hasta minutos en llegar al otro iPhone.
- La prueba real entre dos cuentas Apple solo se puede hacer con los dos iPhone físicos (plan de pruebas manual).

### Copias de seguridad

La sincronización **no es una copia de seguridad**: un borrado se sincroniza igual que una creación.

- **Copia del dispositivo**: los archivos de `Application Support` entran en la copia de seguridad de iCloud del iPhone (automática, pero solo se recupera restaurando el iPhone entero).
- **Copia propia (Fase 9)**: la app generará un archivo de copia versionado (JSON) con los datos privados de los perfiles y la biblioteca, en una carpeta **privada** de iCloud Drive elegida por el usuario (distinta de la compartida), que se podrá restaurar desde la propia app.

---

## 6. Separación de perfiles

| Mecanismo | Qué garantiza |
|---|---|
| Cada registro personal lleva `profileID` | El dueño de cada dato está en el propio dato. |
| Los datos personales solo se leen/escriben mediante `DiaryStore` / `WaterStore`, creados para **un** perfil | Toda consulta filtra por ese perfil; toda modificación comprueba que el dato es suyo (si no, `notFound`). |
| `ProfileStore.delete` borra el perfil **y** todos sus registros | No quedan datos huérfanos de un perfil eliminado. |
| El perfil activo es un ajuste del dispositivo (`UserDefaults`) gestionado por `ProfileSession` | Nunca se sincroniza ni se comparte. |
| Al cambiar de perfil, las pestañas se reconstruyen desde cero (`.id(profile.id)`) | Ninguna pantalla puede conservar en memoria datos del perfil anterior. |
| La biblioteca no tiene `profileID` | Es común por diseño; está en otro archivo. |

Pruebas automáticas dedicadas: [ProfileSeparationTests.swift](../Packages/NutriFitKit/Tests/NutriFitDataTests/ProfileSeparationTests.swift).

---

## 7. Estrategia de pruebas

| Nivel | Qué cubre | Dónde se ejecuta |
|---|---|---|
| Lógica pura (`NutriFitCoreTests`) | Nutrientes, días, validaciones, sesión de perfil; después: motor nutricional, unidades, importadores, duplicados, conflictos | **Windows** (`swift test`) y CI |
| Datos (`NutriFitDataTests`) | CRUD real con SwiftData, separación de perfiles, persistencia en disco tras «cerrar y abrir» | CI: macOS (`swift test`) |
| Interfaz (`NutriFitUITests`) | La app arranca, flujos principales de principio a fin | CI: simulador iOS |
| Manual en iPhone | iCloud entre dos cuentas, notificaciones reales, importación desde redes sociales | Dos iPhone físicos; plan documentado por fase |

Cada fase añade sus pruebas y vuelve a ejecutar todas las anteriores (regresión). Una prueba que no se ha podido ejecutar se indica como **no ejecutada**, nunca como superada.
