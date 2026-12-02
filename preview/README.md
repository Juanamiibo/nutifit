# Vista previa web de NutriFit

Réplica interactiva de la app en el navegador, para revisar cada fase sin instalarla en el iPhone.

- **Abrir en local:** doble clic en `index.html` (funciona sin conexión).
- **Enlace privado:** https://claude.ai/artifact/UQJwd8CZagxGm2jo9rfise (también se ve desde el iPhone).

## Qué es fiel a la app y qué no

| | |
|---|---|
| Fases 1–4 | Como están construidas: mismas pantallas, textos en inglés y reglas. Los cálculos son un port de `NutriFitCore` (`logic.js`) y el catálogo se genera del mismo código Swift (`build-catalog.js`). |
| Fases 5–9 | **Propuestas**, marcadas en amarillo («Propuesta · F5»…). Sirven para decidir antes de programarlas. |
| Diferencias | Es una web: no hay gestos (deslizar para borrar se sustituye por los menús «⋯» y los botones de la ficha), Open Food Facts no está disponible y los datos se guardan solo en este navegador. |

Las notas por fase se guardan en el navegador; «Copiar todas las notas» las copia para pegarlas en el chat.

## Mantenimiento

Al cambiar la app, actualizar la réplica:

1. `node preview/build-catalog.js` si cambia el catálogo.
2. Portar a `logic.js` cualquier regla nueva de `NutriFitCore` y añadir su caso a `logic.test.js`.
3. `node preview/logic.test.js` y `node preview/app.test.js` (recorre todas las fases y pantallas).
