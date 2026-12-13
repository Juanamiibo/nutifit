# NutriFit: instalables por fase

Los `.ipa` de esta carpeta se instalan con **AltStore/SideStore** (Apple ID gratuito; la firma dura 7 días y AltStore la renueva). Se guardan en el repositorio y también se pueden descargar del CI de GitHub (artefacto `NutriFit-ipa`).

Al instalar una versión nueva encima de la anterior **los datos se conservan** (mismo identificador de app; solo se hacen cambios de base de datos compatibles).

| Archivo | Fase | Versión | Commit | CI | Qué incluye |
|---|---|---|---|---|---|
| `NutriFit-fase1.ipa` | 1 | 0.1 (1) | `intento-2` @ Fase 1 | [46746724488](https://github.com/Juanamiibo/nutifit/actions/runs/46746724488) | Crear y cambiar de perfil (máx. 2). Las demás pestañas muestran «pendiente». |
| `NutriFit-fase2.ipa` | 2 | 0.2 (2) | `intento-2` @ Fase 2 | [46751399989](https://github.com/Juanamiibo/nutifit/actions/runs/46751399989) | Biblioteca de recetas: crear, ver, editar, borrar, foto, categorías, favoritos, búsqueda, filtros y aviso de duplicados. Nutrición introducida a mano. |
| `NutriFit-fase3.ipa` | 3 | 0.3 (3) | `intento-2` @ Fase 3 | [46933386517](https://github.com/Juanamiibo/nutifit/actions/runs/46933386517) | Motor nutricional: catálogo USDA de 145 alimentos, Open Food Facts, valores manuales, vincular ingredientes, cálculo Complete/Estimated/Partial, «Use Calculated Values». |
| `NutriFit-fase4.ipa` | 4 | 0.4 (4) | `intento-2` @ Fase 4 | [46934186076](https://github.com/Juanamiibo/nutifit/actions/runs/46934186076) | Diario: cuatro comidas, alimentos/recetas/comidas personalizadas, cantidades en g/ml/unidades/raciones, editar y borrar, resumen diario, Home con el día de hoy, «Add to Diary» en recetas. **Primera versión útil para el día a día.** |
| `NutriFit-fase6.ipa` | 5 y 6 | 0.6 (6) | `intento-2` @ 8b49f1a | [47816271622](https://github.com/Juanamiibo/nutifit/actions/runs/47816271622) | Un perfil por iPhone, objetivos y preferencias, progreso, próxima comida con ideas de recetas, etiquetas de comida y método de preparación, recetas que no gustan ocultas; historial Day/Week/Month con gráficos. |
| `NutriFit-fase9.ipa` | 7, 8 y 9 | 0.9 (9) | `intento-2` @ 2358bb4 | [47820548578](https://github.com/Juanamiibo/nutifit/actions/runs/47820548578) | Importar receta desde texto pegado; agua opcional (añadir y quitar registros) y recordatorios de comidas, agua y resumen; biblioteca compartida en una carpeta de iCloud Drive con conflictos y borrados; copia de seguridad y restauración. |
| `NutriFit-fase9.1.ipa` | 7–9 (correcciones) | 0.9.1 (10) | `intento-2` @ c51a9d5 | [49140708997](https://github.com/Juanamiibo/nutifit/actions/runs/49140708997) | Importar la carpeta del generador de recetas (`tools/recipe-builder`) y archivos .txt; carpeta compartida corregida (un solo selector en Profile, envío automático de recetas, archivos de iCloud pendientes de descarga); agua con − y + de 100 ml y 50 ml; Home sin el «+» de arriba y sin «Today's Meals» (están en Diary). |
