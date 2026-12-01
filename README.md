# NutriFit

App iOS (iPhone, iOS 18+) para registrar la alimentación de dos personas, con una biblioteca de recetas compartida y diarios privados. Interfaz en inglés, sistema métrico, modo claro/oscuro automático.

Se desarrolla **de abajo arriba, por fases**: cada fase termina con funciones reales y probadas antes de empezar la siguiente.

- Estado actual: [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md)
- Arquitectura y decisiones: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## Estructura

```
NutriFit.xcodeproj/        Proyecto Xcode
Config/                    Bundle id, equipo de firma y versión (xcconfig)
NutriFit/                  App SwiftUI
NutriFitUITests/           Pruebas de interfaz (simulador)
Packages/NutriFitKit/      Lógica y datos (sin interfaz) + pruebas
.github/workflows/ci.yml   Compilación y pruebas en un Mac de GitHub Actions
docs/                      Documentación
```

## Pruebas

En Windows (lógica pura):

```powershell
cd "Packages\NutriFitKit"
swift test
```

Completas (datos con SwiftData, app e interfaz): se ejecutan en GitHub Actions al subir cambios, o en un Mac con `xcodebuild test -project NutriFit.xcodeproj -scheme NutriFit -destination 'platform=iOS Simulator,name=iPhone 16'`.

La guía de instalación en los dos iPhone se escribirá cuando la app sea instalable y se haya decidido el tipo de cuenta de Apple (ver decisiones pendientes en el progreso).
