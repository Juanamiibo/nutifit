# NutriFit: progreso del desarrollo

Última actualización: 2026-12-01

Estados: ✅ completada (todos sus criterios verificados) · 🟡 implementada, verificación pendiente · ⏳ no iniciada

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Fundamentos y almacenamiento local | 🟡 Implementada. Lógica verificada en Windows; **falta la compilación de la app y las pruebas de datos/interfaz en CI** |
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
- **CI** (`.github/workflows/ci.yml`): pruebas del paquete en macOS, compilación y todas las pruebas en el simulador iOS, y `NutriFit.ipa` sin firmar.

### Pruebas

| Conjunto | Pruebas | Dónde | Resultado |
|---|---|---|---|
| `NutriFitCoreTests`: nutrientes, días, validación, sesión de perfil | 35 (más casos parametrizados) | Windows, Swift 6.4.3 | ✅ 35/35 superadas, sin avisos del compilador en el código del proyecto |
| `NutriFitDataTests`: CRUD de perfiles, recetas, diario y agua; separación de perfiles; persistencia en disco al cerrar y reabrir; archivos separados | 16 | CI (macOS + simulador iOS) | ⚠️ **No ejecutadas todavía**: SwiftData no existe en Windows |
| `NutriFitUITests`: la app arranca, crea perfil, muestra las 4 pestañas, añade y cambia de perfil | 2 | CI (simulador iOS) | ⚠️ **No ejecutadas todavía** |
| Compilación de la app (Debug simulador y Release iphoneos) | – | CI | ⚠️ **No ejecutada todavía** |

Para completar la Fase 1 hay que ejecutar el CI (subir el proyecto a GitHub) y corregir lo que falle. Hasta entonces la fase **no** se marca como completada.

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
