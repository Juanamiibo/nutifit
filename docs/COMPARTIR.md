# Biblioteca compartida y copia de seguridad

La biblioteca de recetas está **siempre compartida**: los dos iPhone usan la misma carpeta de iCloud Drive. Todo lo que uno crea, edita o borra le llega al otro. Los diarios, objetivos, agua, preferencias y favoritos **nunca** se escriben en esa carpeta.

No hace falta pagar nada: basta el iCloud gratuito (5 GB) de cada uno; las recetas ocupan muy poco.

## 1. Crear y compartir la carpeta (una sola vez, en tu iPhone)

1. Abre la app **Archivos** → **iCloud Drive**.
2. Crea una carpeta nueva: `NutiFit Recipes`.
3. Mantén pulsada la carpeta → **Compartir** → **Colaborar** (o *Compartir carpeta*):
   - **Quién puede acceder**: *Solo las personas que invites*.
   - **Permiso**: *Pueden hacer cambios*.
4. Envía la invitación a tu padre por Mensajes o Mail.
5. Tu padre abre la invitación en su iPhone: la carpeta aparece en **su** iCloud Drive (en la sección *Compartido*).

> Requisitos: iCloud Drive activado en los dos iPhone (*Ajustes → [nombre] → iCloud → iCloud Drive*).

## 2. Conectar NutiFit en cada iPhone

1. NutiFit → **Profile → Shared Library → Choose Shared Folder…** (también se ofrece la primera vez que abres la app).
2. Elige la carpeta `NutiFit Recipes`, no una carpeta de dentro, y pulsa *Abrir*.
3. NutiFit crea dentro el archivo `NutiFit Library.json` y la subcarpeta `devices/`, y copia allí tus recetas.
4. Haz lo mismo en el otro iPhone con **la misma carpeta**.

En *Shared Library* verás *Up to date*, la hora de la última sincronización y *iPhones using it: 2*.

## 3. Copia de seguridad de tus datos privados (cada uno en su iPhone)

1. En la app Archivos → iCloud Drive, crea una carpeta **que no compartas**: `NutiFit Backup`.
2. NutiFit → **Profile → Backup of Private Data → Choose Backup Folder…** → elige esa carpeta.
3. NutiFit guarda allí un archivo `NutiFit Backup XXXX.json` y lo actualiza solo cada vez que sales de la app.

NutiFit **no permite** usar como copia de seguridad la carpeta compartida ni una carpeta dentro de ella, para que tu diario no se comparta nunca.

## Cómo funciona la sincronización

- NutiFit sincroniza al abrirse, cada 30 segundos mientras está abierta, tras cada cambio en una receta y al salir.
- Cada iPhone escribe solo en su propia subcarpeta (`devices/<id>/`), así iCloud Drive nunca tiene dos iPhone modificando el mismo archivo.
- **Sin conexión** todo funciona; iCloud Drive sube los archivos cuando vuelve la conexión.
- **Si los dos editáis la misma receta a la vez** (por ejemplo, uno sin conexión): se queda la edición más reciente y la otra se guarda como receta aparte, "… (conflicted copy)". No se pierde nada; borrad la que sobre.
- **Si uno borra una receta mientras el otro la edita**: gana la edición, para no perder trabajo.
- iCloud Drive suele tardar entre unos segundos y un par de minutos en llevar los cambios al otro iPhone. *Sync Now* fuerza una comprobación inmediata.

**No edites ni borres a mano** los archivos de la carpeta compartida.

## Qué pasa si…

| Situación | Resultado |
|---|---|
| Borro NutiFit o cambio de iPhone | Instala NutiFit, conecta la misma carpeta compartida (vuelven todas las recetas) y en *Backup → Restore from Backup…* elige tu archivo de copia (vuelven perfiles, diario, agua, objetivos y favoritos). |
| La firma de 7 días caduca | La app no abre hasta renovar en AltStore; no se pierde nada. |
| Mi padre deja de compartir la carpeta, o la carpeta se borra | *Shared Library* muestra un aviso. Las recetas siguen en cada iPhone; conectad una carpeta nueva y se vuelven a copiar. |
| Desconecto la biblioteca | Las recetas siguen en el iPhone, pero los cambios ya no llegan al otro. |
| iCloud Drive lleno | Aparece un aviso; los datos siguen en el iPhone. |

## Privacidad

- La carpeta compartida solo contiene recetas (JSON). Una prueba automatizada (`testDiaryDataNeverReachesTheFolder`) comprueba que ningún dato del diario llega a ella.
- La copia de seguridad está en **tu** iCloud Drive, en una carpeta que no compartes.
- Además, si tienes activada la copia de seguridad de iCloud del propio iPhone, también incluye los datos de NutiFit.
