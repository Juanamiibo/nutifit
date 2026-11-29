# Instalación sin Mac y sin pagar

Resumen: **GitHub compila** la app en un Mac en la nube → descargas `NutiFit.ipa` → **AltStore** la instala en cada iPhone desde Windows con un Apple ID gratuito.

## Lo que necesitas

- El PC con Windows (este).
- Una cuenta gratuita de **GitHub**.
- Un **Apple ID** gratuito por iPhone (vale el que ya usáis).
- Los dos iPhone con iOS 18 o posterior y un cable USB.

## Parte 1: Compilar en GitHub (una vez, y cada vez que cambie el código)

1. Crea una cuenta en [github.com](https://github.com) si no tienes.
2. Crea un repositorio nuevo, por ejemplo `nutifit`.
   - **Público**: minutos de compilación ilimitados y gratis. El código queda visible, pero no contiene datos personales.
   - **Privado**: también gratis, pero con un límite mensual de minutos de Mac (unas 15–20 compilaciones al mes).
3. Sube el proyecto. Desde PowerShell, en la carpeta del proyecto:
   ```powershell
   git remote add origin https://github.com/TU_USUARIO/nutifit.git
   git push -u origin main
   ```
   La primera vez Git abrirá el navegador para iniciar sesión en GitHub.
4. En GitHub, pestaña **Actions**: la compilación *Build NutiFit* empieza sola y tarda entre 10 y 20 minutos.
   - ✅ Verde: entra en la ejecución y descarga el artefacto **NutiFit-ipa** (un `.zip` que contiene `NutiFit.ipa`).
   - ❌ Rojo: descarga **build-logs**. Los errores están en `test.log` o `build.log`. Este primer intento es el que compila la app por primera vez, así que es posible que haya que corregir algo.

## Parte 2: Preparar AltStore en Windows (una vez)

Sigue la guía oficial de [altstore.io](https://altstore.io) ("AltStore Classic" → Windows). En resumen:

1. Instala **iTunes** e **iCloud para Windows** descargados **desde la web de Apple** (no desde Microsoft Store; AltServer lo requiere).
2. Instala **AltServer** para Windows y ábrelo (aparece en la bandeja del sistema).
3. Conecta el iPhone por cable, desbloquéalo y pulsa *Confiar en este ordenador*. En iTunes, activa *Sincronizar con este iPhone por Wi-Fi* (permite renovar sin cable).
4. Icono de AltServer → **Install AltStore** → tu iPhone → introduce el Apple ID.
5. En el iPhone:
   - **Ajustes → General → VPN y gestión de dispositivos** → confía en tu Apple ID.
   - **Ajustes → Privacidad y seguridad → Modo de desarrollador** → activar y reiniciar.

## Parte 3: Instalar NutiFit

1. Descomprime el artefacto descargado: obtienes `NutiFit.ipa`.
2. Elige una de estas dos formas:
   - **Desde el PC**: con el iPhone conectado, pulsa Mayús + clic en el icono de AltServer → *Sideload .ipa…* → elige `NutiFit.ipa`.
   - **Desde el iPhone**: pasa `NutiFit.ipa` al iPhone (por iCloud Drive, por ejemplo) → abre AltStore → *My Apps* → **+** → elige el archivo.
3. Abre NutiFit y crea tu perfil.

Repite las partes 2 y 3 con el iPhone de tu padre. Puede usar su propio Apple ID en AltStore.

## Renovación cada 7 días

Con un Apple ID gratuito, Apple hace que las apps instaladas así caduquen a los 7 días. **Los datos no se pierden.**

- AltStore renueva automáticamente cuando el iPhone y el PC (con AltServer abierto) están en la misma red Wi-Fi.
- También puedes renovar a mano: AltStore → *My Apps* → *Refresh All*.
- Si se pasa la fecha, NutiFit no abre hasta renovar; al renovar vuelve todo como estaba.
- **Alternativa sin PC para renovar**: [SideStore](https://sidestore.io). Tras una configuración inicial desde el PC, renueva desde el propio iPhone.

Límites del Apple ID gratuito: 3 apps instaladas así por iPhone y 10 identificadores de app por semana. A NutiFit le basta con 1.

## Actualizar NutiFit

1. Sube los cambios a GitHub (`git push`) y espera la compilación verde.
2. Descarga el nuevo `NutiFit.ipa` e instálalo igual que en la Parte 3. Se instala encima de la app anterior y **conserva los datos**.

## Primer uso

1. Crea tu perfil (nombre y objetivo).
2. NutiFit te propone conectar la **biblioteca compartida**: sigue [COMPARTIR.md](COMPARTIR.md).
3. En *Profile → Backup of Private Data* elige la carpeta de copia de seguridad. Es muy recomendable: si la app se borra, es lo que permite recuperar el diario.
4. Opcional: en *Profile → Goals & Targets* introduce tus objetivos diarios, y en *Profile → Water Tracking* activa el agua.

## Seguridad del Apple ID

AltStore usa tu Apple ID solo para firmar la app con Apple (igual que haría Xcode) y lo guarda en el PC. Si prefieres no usar tu Apple ID principal, puedes crear uno gratuito solo para firmar. **El iCloud del iPhone** (donde está la carpeta compartida) **sigue siendo el tuyo**, sea cual sea el Apple ID que uses en AltStore.
