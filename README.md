# NutiFit

Aplicación iOS (iPhone, iOS 18+) para gestionar recetas, comidas diarias y objetivos nutricionales de **dos personas**, con una **biblioteca de recetas compartida** y **diarios completamente privados**.

- Interfaz en inglés, sistema métrico, tema claro/oscuro automático.
- Pestañas: **Home · Recipes · Diary · Profile**.
- **Coste cero**: sin Mac, sin cuenta de Apple Developer de pago, sin servidor. SwiftUI + SwiftData + Swift Charts, sin dependencias externas.

## Cómo funciona sin pagar nada

| Necesidad | Solución gratuita |
|---|---|
| Compilar sin Mac | **GitHub Actions** compila y prueba la app en un Mac en la nube (gratis en repositorios públicos; los privados tienen minutos gratis al mes). Produce el archivo `NutiFit.ipa`. |
| Instalar en los iPhone | **AltStore** (o SideStore) desde Windows con un **Apple ID gratuito**. La firma dura 7 días y AltStore la renueva automáticamente. |
| Biblioteca compartida | Una **carpeta compartida de iCloud Drive** (plan gratuito de 5 GB). Los dos iPhone eligen la misma carpeta y las recetas se sincronizan solas. |
| Copia de seguridad privada | Un archivo de copia automático en una carpeta privada de iCloud Drive que eliges tú. |

## Estado del proyecto

| Parte | Estado |
|---|---|
| `Packages/NutiFitCore`: motor nutricional, unidades, catálogo, importadores, duplicados, **sincronización (fusión con vectores de versión)**, filtros, notificaciones | **Compilado y probado en Windows: 110 pruebas, 0 fallos** (Swift 6.4.3) |
| App iOS (`NutiFit/`) | **Escrita y revisada, sin compilar todavía.** La primera ejecución de GitHub Actions la compilará; si hay errores, aparecerán en el registro y se corrigen. |
| Pruebas de la app (`NutiFitTests/`, 34 pruebas: separación de perfiles, sincronización con archivos reales entre dos "iPhone" simulados, copia de seguridad, importación PDF/DOCX/TXT) | **Escritas, sin ejecutar**: se ejecutan en GitHub Actions |
| Sincronización real entre dos iPhone por iCloud Drive | **Sin probar**: plan manual en [docs/PRUEBAS.md](docs/PRUEBAS.md) |

> El catálogo nutricional ([FoodCatalog.json](Packages/NutiFitCore/Sources/NutiFitCore/Resources/FoodCatalog.json)) contiene ~70 alimentos con valores de USDA FoodData Central (SR Legacy) transcritos y redondeados; cada uno incluye su descripción USDA para poder contrastarlo.

## Guías

1. [docs/INSTALACION.md](docs/INSTALACION.md): compilar con GitHub e instalar en los iPhone desde Windows.
2. [docs/COMPARTIR.md](docs/COMPARTIR.md): crear la carpeta compartida, conectar los dos iPhone y configurar la copia de seguridad.
3. [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md): decisiones técnicas, datos, motor nutricional y sincronización.
4. [docs/PRUEBAS.md](docs/PRUEBAS.md): pruebas automatizadas y plan de pruebas manuales.

## Estructura

```
.github/workflows/ios.yml    Compilación, pruebas e IPA en GitHub Actions (Mac en la nube)
NutiFit.xcodeproj/           Proyecto Xcode
Config/                      xcconfig, Info.plist, entitlements (vacío: no requiere capacidades de pago)
NutiFit/                     App iOS
  App/                       Punto de entrada y composición
  Persistence/               Modelos SwiftData, repositorios, copia de seguridad
  Sync/                      Biblioteca compartida por carpeta (iCloud Drive)
  Services/                  Errores, perfiles, Open Food Facts, importación, notificaciones
  DesignSystem/, Features/   Interfaz
NutiFitTests/                Pruebas de la app (simulador iOS)
Packages/NutiFitCore/        Lógica sin interfaz + 110 pruebas (se ejecutan en Windows)
docs/                        Documentación
```

## Pruebas del núcleo en Windows

```powershell
cd Packages\NutiFitCore
swift test
```

## Si algún día pagáis la cuenta de desarrollador

La versión con CloudKit/CKShare está guardada en git con la etiqueta `cloudkit-version`.
