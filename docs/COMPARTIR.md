# Compartir la biblioteca de recetas con el segundo iPhone

Solo se comparten **recetas**. Diarios, historial, objetivos, preferencias, agua y favoritos siguen siendo privados de cada persona.

## Antes de empezar

- NutiFit instalado en **los dos** iPhone (ver [INSTALACION.md](INSTALACION.md)), compilado con iCloud activado.
- Cada iPhone con **su propio Apple ID** en iCloud, y NutiFit permitido en *Ajustes → [nombre] → iCloud → Apps que usan iCloud*.
- Conexión a Internet en ambos.
- Decidid quién es el **propietario** de la biblioteca (por ejemplo, tú). Si los dos tenéis ya recetas, el que se una podrá añadir las suyas a la biblioteca compartida.

## En el iPhone del propietario

1. Abre NutiFit → **Profile → Recipe Sharing & Sync**.
2. Comprueba que el estado es *Up to date*. Si pone *Not signed in to iCloud* o *Off*, revisa la configuración de iCloud.
3. Pulsa **Share Recipe Library…**.
4. En la hoja de iCloud elige:
   - **Quién puede acceder**: *Solo las personas que invites*.
   - **Permiso**: *Puede hacer cambios* (para que tu padre pueda añadir, editar y borrar recetas). Con *Solo ver*, podrá consultarlas pero no modificarlas.
5. Envía la invitación por **Mensajes** o **Mail** al teléfono o email del Apple ID de tu padre.

## En el iPhone del participante

1. Abre el enlace de la invitación **en el iPhone que tiene NutiFit instalado**.
2. iOS abre NutiFit y acepta la invitación. Aparece el aviso *You joined the shared recipe library*.
3. En **Profile → Recipe Sharing & Sync** debe poner *Shared by …*.
4. Si ya tenía recetas propias, aparece **Add My N Recipes to the Shared Library**: púlsalo para que las vea el propietario.

## Comprobación rápida

1. En el iPhone del participante: **Recipes → + → New Recipe**, crea "Test" y guarda.
2. En el iPhone del propietario aparece en unos segundos (puedes forzarlo con **Sync Now** o tirando hacia abajo en *Recipe Sharing & Sync*).
3. Edita la receta en el propietario → el cambio llega al participante.
4. Bórrala (pide confirmación) → desaparece de los dos.

## Gestión

- **Ver o quitar participantes, dejar de compartir**: propietario → *Manage Sharing…*.
- **Abandonar la biblioteca**: participante → *Leave Shared Library* (pide confirmación). Las recetas compartidas desaparecen de su iPhone; el propietario las conserva.
- **Favoritos**: cada persona marca los suyos; no se comparten.
- **Ediciones a la vez sin conexión**: se conserva la más reciente y la otra se guarda como "… (conflicted copy)". Revisad y borrad la que sobre.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
|---|---|---|
| El enlace abre iCloud.com o no hace nada | NutiFit no está instalado en ese iPhone, o está compilado sin iCloud | Instala NutiFit con iCloud activado y vuelve a abrir el enlace. |
| "This invitation isn't for NutiFit's recipe library" | Las dos instalaciones usan identificadores distintos | Compila ambas desde el mismo proyecto con el mismo `NUTIFIT_BUNDLE_ID`. |
| El participante no puede editar | Se compartió con permiso *Solo ver* | Propietario → *Manage Sharing…* → cambia el permiso. |
| No aparecen cambios | Sin conexión, o iCloud no activo para NutiFit | Revisa la conexión y *Ajustes → [nombre] → iCloud*. Pulsa *Sync Now*. |
| Instalada por TestFlight y no comparte | Esquema no desplegado a Production | Ver [CLOUDKIT.md](CLOUDKIT.md#entornos-development-y-production). |
