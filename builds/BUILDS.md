# NutriFit: instalables por fase

Los `.ipa` de esta carpeta se instalan con **AltStore/SideStore** (Apple ID gratuito; la firma dura 7 días y AltStore la renueva). No se suben a git: se descargan del CI de GitHub (artefacto `NutriFit-ipa`).

Al instalar una versión nueva encima de la anterior **los datos se conservan** (mismo identificador de app; solo se hacen cambios de base de datos compatibles).

| Archivo | Fase | Versión | Commit | CI | Qué incluye |
|---|---|---|---|---|---|
| `NutriFit-fase1.ipa` | 1 | 0.1 (1) | `intento-2` @ Fase 1 | [46746724488](https://github.com/Juanamiibo/nutifit/actions/runs/46746724488) | Crear y cambiar de perfil (máx. 2). Las demás pestañas muestran «pendiente». |
