# NutriFit: instalables por fase

Los `.ipa` de esta carpeta se instalan con **AltStore/SideStore** (Apple ID gratuito; la firma dura 7 días y AltStore la renueva). No se suben a git: se descargan del CI de GitHub (artefacto `NutriFit-ipa`).

Al instalar una versión nueva encima de la anterior **los datos se conservan** (mismo identificador de app; solo se hacen cambios de base de datos compatibles).

| Archivo | Fase | Versión | Commit | CI | Qué incluye |
|---|---|---|---|---|---|
| `NutriFit-fase1.ipa` | 1 | 0.1 (1) | `intento-2` @ Fase 1 | [46746724488](https://github.com/Juanamiibo/nutifit/actions/runs/46746724488) | Crear y cambiar de perfil (máx. 2). Las demás pestañas muestran «pendiente». |
| `NutriFit-fase2.ipa` | 2 | 0.2 (2) | `intento-2` @ Fase 2 | [46751399989](https://github.com/Juanamiibo/nutifit/actions/runs/46751399989) | Biblioteca de recetas: crear, ver, editar, borrar, foto, categorías, favoritos, búsqueda, filtros y aviso de duplicados. Nutrición introducida a mano. |
