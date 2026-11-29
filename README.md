# NutiFit

Aplicación iOS (iPhone, iOS 18+) para gestionar recetas, comidas diarias y objetivos nutricionales de **dos personas**, con una **biblioteca de recetas compartida por iCloud** y **diarios completamente privados**.

- Interfaz en inglés, sistema métrico, tema claro/oscuro automático.
- Pestañas: **Home · Recipes · Diary · Profile**.
- Sin servidor propio: SwiftUI + SwiftData + CloudKit (CKSyncEngine + CKShare) + Swift Charts. Sin dependencias externas.

---

## Estado del proyecto (léelo primero)

| Parte | Estado | Cómo se ha comprobado |
|---|---|---|
| `Packages/NutiFitCore` (motor nutricional, unidades, catálogo, importadores TXT/DOCX/HTML/redes, duplicados, conflictos, filtros, notificaciones) | **Compilado y probado** | `swift test` con Swift 6.4.3: **98 pruebas, 0 fallos** |
| App iOS (`NutiFit/`: SwiftUI, SwiftData, CloudKit, PDFKit) | **Escrita, sin compilar todavía** | Se desarrolló en Windows, donde Xcode no existe. Se revisó a mano y con revisiones independientes, pero **la primera compilación en Xcode puede mostrar algún error** que habrá que corregir |
| Pruebas de la app (`NutiFitTests/`: separación de perfiles, repositorios, mapeo CloudKit, importación PDF/DOCX/TXT reales) | **Escritas, sin ejecutar** | Requieren Xcode + simulador |
| Sincronización entre dos iPhone | **No probada** | Requiere Mac, cuenta de Apple Developer de pago, dos Apple ID y dos dispositivos. Hay un plan de pruebas manual en [docs/PRUEBAS.md](docs/PRUEBAS.md) |

> Nada de lo marcado "sin compilar" o "no probado" debe considerarse verificado. El catálogo nutricional ([FoodCatalog.json](Packages/NutiFitCore/Sources/NutiFitCore/Resources/FoodCatalog.json)) contiene valores de USDA FoodData Central (SR Legacy) transcritos y redondeados; cada alimento indica su descripción USDA original para poder contrastarlo. Conviene revisar los que más uséis.

---

## Requisitos

- Un **Mac** con **Xcode 16** o posterior (iOS 18 SDK).
- **Cuenta de Apple Developer de pago** (99 €/año) para iCloud. Con una cuenta gratuita ("Personal Team") la app funciona pero **sin iCloud** (sin compartir ni copia de seguridad), y la instalación caduca a los 7 días. Ver [modo local](docs/INSTALACION.md#modo-sin-icloud).
- Dos iPhone con iOS 18+, cada uno con su Apple ID iniciado en iCloud.

## Puesta en marcha rápida

1. **Abrir** `NutiFit.xcodeproj` en Xcode.
2. **Configurar el identificador**: edita [Config/NutiFit.xcconfig](Config/NutiFit.xcconfig) y cambia `NUTIFIT_BUNDLE_ID = com.yourname.nutifit` por uno tuyo (p. ej. `com.tuapellido.nutifit`).
3. **Firmar**: target *NutiFit* → *Signing & Capabilities* → elige tu *Team*. Comprueba que en *iCloud → Containers* aparecen marcados `iCloud.<tu id>` e `iCloud.<tu id>.library` (si salen en rojo, pulsa el botón de refrescar).
4. **Probar**: elige un simulador de iPhone y pulsa ⌘U (pruebas) y ⌘R (ejecutar).
5. **Instalar en el iPhone**: conecta el iPhone, actívale el *Modo de desarrollador* y pulsa ⌘R.
6. **Compartir la biblioteca** con el segundo iPhone: [docs/COMPARTIR.md](docs/COMPARTIR.md).

Guías completas:

- [docs/INSTALACION.md](docs/INSTALACION.md): instalación en un iPhone paso a paso.
- [docs/CLOUDKIT.md](docs/CLOUDKIT.md): configuración de CloudKit, permisos y qué datos hay en cada base de datos.
- [docs/COMPARTIR.md](docs/COMPARTIR.md): compartir la biblioteca con el segundo iPhone.
- [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md): decisiones técnicas, modelo de datos, motor nutricional y sincronización.
- [docs/PRUEBAS.md](docs/PRUEBAS.md): pruebas automatizadas, resultados y plan de pruebas manuales.

## Estructura

```
NutiFit.xcodeproj/           Proyecto Xcode (carpetas sincronizadas de Xcode 16) + esquema compartido
Config/                      xcconfig (identificadores), Info.plist, entitlements
NutiFit/                     App iOS
  App/                       Punto de entrada, AppDelegate/SceneDelegate (aceptar invitaciones), configuración
  Persistence/               Modelos SwiftData (almacén privado y almacén de biblioteca) y repositorios
  Sync/                      CKSyncEngine para la biblioteca + gestión de CKShare
  Services/                  Errores, sesión de perfil, Open Food Facts, importación, notificaciones, conectividad
  DesignSystem/              Componentes reutilizables (tarjetas, anillos, barras, campos numéricos…)
  Features/                  Home, Recipes, Import, Diary, Profile
  Resources/                 Assets (icono, color de acento)
NutiFitTests/                Pruebas de la app (simulador)
Packages/NutiFitCore/        Paquete Swift multiplataforma con toda la lógica sin interfaz + 98 pruebas
docs/                        Documentación
```

## Ejecutar las pruebas del núcleo sin Xcode

En cualquier máquina con Swift 5.9+ (macOS, Linux o Windows):

```bash
cd Packages/NutiFitCore
swift test
```

## Qué debes configurar tú (no se ha inventado nada)

- `NUTIFIT_BUNDLE_ID` en `Config/NutiFit.xcconfig`.
- Tu *Development Team* en Xcode.
- Los dos contenedores de iCloud se derivan automáticamente del identificador; Xcode los registra en tu cuenta al activar la capacidad.
- Antes de distribuir por TestFlight/App Store: desplegar el esquema de CloudKit a *Production* (ver [docs/CLOUDKIT.md](docs/CLOUDKIT.md)).
