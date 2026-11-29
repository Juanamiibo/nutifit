# Instalación en un iPhone

## Lo que necesitas

| Elemento | Por qué |
|---|---|
| Mac con Xcode 16 o posterior | Compilar e instalar apps iOS solo es posible desde macOS. |
| Apple ID con **Apple Developer Program** (de pago) | Necesario para iCloud (compartir recetas y copia de seguridad) y para que la instalación dure 1 año. |
| iPhone con iOS 18 o posterior y cable | La primera instalación se hace por cable (después puede ser por Wi-Fi). |

## Paso 1: Abrir el proyecto

1. Copia la carpeta del proyecto al Mac.
2. Abre `NutiFit.xcodeproj`. Xcode resolverá el paquete local `NutiFitCore` automáticamente.

## Paso 2: Configurar firma e iCloud

1. Abre `Config/NutiFit.xcconfig` y cambia:
   ```
   NUTIFIT_BUNDLE_ID = com.yourname.nutifit
   ```
   por un identificador tuyo y único, por ejemplo `com.garcia.nutifit`. No uses espacios ni acentos.
2. En Xcode: selecciona el proyecto → target **NutiFit** → pestaña **Signing & Capabilities**.
3. Marca *Automatically manage signing* y elige tu **Team**.
4. En la sección **iCloud** deben aparecer *CloudKit* marcado y dos contenedores:
   - `iCloud.com.garcia.nutifit`
   - `iCloud.com.garcia.nutifit.library`

   Si aparecen en rojo o no existen, pulsa el botón ↻ (refrescar) o el **+** para crearlos con exactamente esos nombres. Xcode los registra en tu cuenta.
5. Deben aparecer también **Push Notifications** y **Background Modes → Remote notifications** (ya vienen en los archivos de configuración). Si Xcode muestra un aviso para corregir el perfil de aprovisionamiento, pulsa *Try Again* o *Fix*.

## Paso 3: Ejecutar las pruebas en el simulador

1. Elige un simulador (p. ej. *iPhone 16*).
2. **Product → Test** (⌘U). Se ejecutan las pruebas de la app y las del paquete `NutiFitCore`.
3. Si hay errores de compilación, consulta la sección *Si la compilación falla* más abajo.

## Paso 4: Instalar en tu iPhone

1. En el iPhone: **Ajustes → Privacidad y seguridad → Modo de desarrollador → Activar** y reinicia (iOS lo pide la primera vez que conectas el iPhone a Xcode).
2. Conecta el iPhone por cable y desbloquéalo; acepta *Confiar en este ordenador*.
3. En Xcode, elige tu iPhone como destino y pulsa **Run** (⌘R).
4. La primera vez, si iOS dice "desarrollador no fiable": **Ajustes → General → VPN y gestión de dispositivos → [tu cuenta] → Confiar**.
5. Comprueba que el iPhone tiene iCloud activo: **Ajustes → [tu nombre] → iCloud**.

## Paso 5: Instalar en el iPhone de tu padre

Repite el paso 4 con su iPhone conectado a tu Mac (con tu cuenta de desarrollador; Xcode registra el dispositivo automáticamente). Él usa **su propio Apple ID** en su iPhone. Después sigue [COMPARTIR.md](COMPARTIR.md).

> Alternativa sin cable: TestFlight. Requiere crear la app en App Store Connect, subir una compilación (*Product → Archive*) y **desplegar el esquema de CloudKit a Production** antes (ver [CLOUDKIT.md](CLOUDKIT.md)).

## Primer uso

1. Crea tu perfil (nombre y objetivo).
2. En *Profile → Goals & Targets* introduce tus objetivos diarios, si quieres. NutiFit no los calcula.
3. En *Profile → Water Tracking* activa el agua si la quieres registrar.
4. Para un segundo perfil en el mismo iPhone: *Profile → Add Profile*.

## Modo sin iCloud

Con una cuenta gratuita ("Personal Team") la capacidad iCloud no está disponible. Para compilar sin iCloud, en `Config/NutiFit.xcconfig`:

```
NUTIFIT_CLOUDKIT_ENABLED = NO
CODE_SIGN_ENTITLEMENTS = Config/NutiFit-LocalOnly.entitlements
```

La app funciona igual pero **sin compartir recetas ni copia de seguridad en iCloud**, y la instalación caduca a los 7 días (hay que volver a instalar desde Xcode; los datos se conservan).

## Si la compilación falla

La app se escribió sin acceso a Xcode, así que es posible algún error de compilación menor (un nombre de API, una etiqueta de argumento). Xcode indica el archivo y la línea; la corrección suele ser de una línea. Las partes con más lógica (motor nutricional, importación, conflictos) están en `NutiFitCore`, que sí está compilado y probado.

## Actualizar la app

Vuelve a pulsar ⌘R con el iPhone conectado. Los datos se conservan.
