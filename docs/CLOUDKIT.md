# CloudKit: configuración, permisos y datos

## Contenedores

NutiFit usa **dos contenedores de iCloud**, derivados de `NUTIFIT_BUNDLE_ID` (`Config/NutiFit.xcconfig`):

| Contenedor | Contenido | Quién puede verlo |
|---|---|---|
| `iCloud.<id>` | Copia de seguridad de los **datos privados** (perfiles, diario, agua, objetivos, preferencias, favoritos, comidas personalizadas, creadores, alimentos propios). Lo gestiona SwiftData en la zona `com.apple.coredata.cloudkit.zone` de la base de datos **privada**. | Solo el Apple ID del iPhone. |
| `iCloud.<id>.library` | **Solo recetas** (tipo de registro `Recipe`) en la zona `RecipeLibrary`. Base de datos privada del propietario, compartida con un `CKShare` de zona; el participante la ve en su base de datos *shared*. | El propietario y las personas invitadas. |

Separarlos en dos contenedores garantiza que compartir la biblioteca nunca pueda exponer datos del diario.

## Configuración en Xcode (resumen)

Target *NutiFit* → *Signing & Capabilities*:

- **iCloud**: *CloudKit* marcado; contenedores `iCloud.<id>` e `iCloud.<id>.library` marcados.
- **Push Notifications** (CloudKit avisa de cambios con notificaciones silenciosas).
- **Background Modes → Remote notifications**.

Estos valores ya están en `Config/NutiFit.entitlements` y `Config/Info.plist` (`CKSharingSupported = YES`, `UIBackgroundModes = remote-notification`). Xcode solo tiene que registrarlos en tu cuenta al elegir el Team.

## Permisos

| Permiso | Cuándo se pide | Si se deniega |
|---|---|---|
| Notificaciones | Al activar por primera vez un tipo de recordatorio en *Profile → Notifications* | No se programa ningún aviso; la pantalla muestra un acceso a Ajustes. |
| iCloud | No hay diálogo: depende de que el iPhone tenga sesión iniciada en iCloud y NutiFit activado en *Ajustes → [nombre] → iCloud → Apps que usan iCloud* | La app funciona en local; *Profile → Recipe Sharing & Sync* muestra el motivo. |
| Archivos | El selector de documentos da acceso puntual al archivo elegido | — |

NutiFit no pide ubicación, cámara, contactos ni Salud.

## Entornos Development y Production

- Las compilaciones instaladas desde Xcode usan el entorno **Development**. Allí CloudKit crea el esquema automáticamente la primera vez que se guarda cada tipo de registro. Si ambos iPhone tienen la app instalada desde Xcode, comparten sin hacer nada más.
- TestFlight y App Store usan **Production**. Antes de distribuir:
  1. Usa la app en Development hasta que existan todos los tipos de registro (crea una receta, registra comida, agua, una comida personalizada, un favorito y un creador).
  2. Entra en [CloudKit Console](https://icloud.developer.apple.com/) → cada contenedor → *Schema* → **Deploy Schema Changes…** → Production.
  3. Repite para **los dos** contenedores.

## Qué pasa en cada situación

| Situación | Resultado |
|---|---|
| Sin conexión | Todo funciona en local. Los cambios se guardan y se envían al recuperar la conexión. |
| Cerrar la app | Los datos ya están guardados en disco (SwiftData) y la cola de sincronización también. |
| Reinstalar la app | Al abrirla con el mismo Apple ID: los datos privados se descargan de `iCloud.<id>` (si la copia de seguridad estaba activada) y las recetas de `iCloud.<id>.library`. Si eras participante de una biblioteca compartida, se vuelve a conectar sola. |
| Cambiar de iPhone | Igual que reinstalar: mismo Apple ID → se recupera todo. La copia de seguridad del dispositivo (iCloud Backup/Finder) también incluye los datos, como segunda red de seguridad. |
| Copia de seguridad privada desactivada | Los datos privados solo están en el iPhone (y en la copia de seguridad general del dispositivo). |
| Cerrar sesión de iCloud | Las recetas propias se conservan; las de una biblioteca ajena desaparecen del iPhone. |
| Almacenamiento de iCloud lleno | Se muestra en *Recipe Sharing & Sync*; los datos siguen en el iPhone. |

## Seguridad

- Los datos de las recetas en CloudKit van en campos **cifrados de extremo a extremo** (`encryptedValues`); ni siquiera se ven en CloudKit Console.
- La base de datos privada de cada persona solo es accesible con su Apple ID.
- El `CKShare` se crea con `publicPermission = .none`: solo entran los invitados.
- Los archivos locales usan la protección de datos de iOS (`completeUntilFirstUserAuthentication`).
- No hay claves de API ni credenciales en el código. Open Food Facts no requiere clave.
