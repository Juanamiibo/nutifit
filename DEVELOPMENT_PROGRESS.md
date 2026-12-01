# NutriFit: progreso del desarrollo

Última actualización: 2026-12-01

Estados: ✅ completada (todos sus criterios verificados) · 🟡 implementada, verificación pendiente · ⏳ no iniciada

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Fundamentos y almacenamiento local | ✅ Completada (CI run 46745946071) |
| 2 | Biblioteca de recetas | ⏳ |
| 3 | Motor nutricional | ⏳ |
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

## Decisiones del usuario

| Fecha | Decisión |
|---|---|
| 2026-12-01 | **Sin cuenta de Apple Developer de pago.** La biblioteca compartida será una carpeta compartida de iCloud Drive y la instalación se hará con AltStore/SideStore (firma de 7 días renovable). Ver [docs/ARCHITECTURE.md §5](docs/ARCHITECTURE.md#5-biblioteca-compartida-e-icloud-diseño-para-la-fase-9). |
| 2026-12-01 | **GitHub**: mismo repositorio (`Juanamiibo/nutifit`). La rama del intento anterior pasa a llamarse `intento-1-fallido`; este desarrollo va en la rama `intento-2`. |

## Errores conocidos

- Ninguno detectado en el código verificado. La capa SwiftData y la interfaz no se han compilado aún (ver Pruebas).

## Funcionalidades pendientes

Todo lo correspondiente a las fases 2 a 10.
