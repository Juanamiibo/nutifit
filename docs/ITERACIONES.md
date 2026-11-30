# Iteraciones

NutiFit se desarrolla por iteraciones pequeñas. En cada una se elige **una** experiencia, se describe aquí cómo debe sentirse, se implementa, la probáis en el iPhone y se ajusta antes de pasar a la siguiente.

---

## Iteración 1: Registrar una comida (en curso)

**Objetivo:** registrar una comida de 3–4 alimentos en menos de 30 segundos, tres veces al día.

### Al abrir la app (Home)

Arriba del todo, sin hacer scroll:

1. **Hoy**: calorías registradas frente al objetivo y una barra por macronutriente, en una sola tarjeta compacta.
2. **Registrar comida**: cuatro botones grandes (Breakfast, Lunch, Snack, Dinner). Cada uno muestra lo ya registrado (p. ej. "640 kcal") o "Add". El que corresponde a la hora actual aparece destacado ("Now").

Debajo: el agua (si está activada), lo comido hoy y, al final, los gráficos de tendencia.

El botón **+** de la barra superior da acceso a *Log Water*, *New Recipe* e *Import Recipe*.

### Registrar (una sola pantalla para toda la comida)

```
Lunch ▾                                    Done
[🔍 Add food, recipe or meal               ]

IN THIS LUNCH                        640 kcal
  Chicken breast, raw · 100 g          120 kcal
  Rice, cooked · 150 g                 195 kcal
  …
RECENT
  Greek yogurt · 125 g · 74 kcal           (+)
  Banana · 1 pc · 105 kcal                 (+)
```

- Escribes "pollo" → resultados: tus **recetas**, tus **comidas guardadas**, **alimentos** del catálogo y **Open Food Facts** (se busca solo, sin pulsar nada).
- Tocas un resultado → hoja pequeña de **cantidad**: campo numérico ya activo, unidad (g / ración / pieza) y atajos (50 · 100 · 150 · 200 g). Se ven las calorías al momento. **Add**.
- Vuelves a la misma pantalla: el alimento aparece en la lista, la búsqueda se vacía y el teclado queda listo para el siguiente.
- **Recientes**: lo que sueles comer, con la última cantidad. El **(+)** lo añade otra vez con un toque; tocar la fila permite cambiar la cantidad.
- Cada alimento se guarda al añadirlo (no se pierde nada si sales). **Done** cierra la pantalla.
- Para quitar algo de la lista, deslízalo (pide confirmación).
- El título permite cambiar de comida (Lunch ▾).

La misma pantalla se abre desde el Diario ("Add to Lunch") y desde los botones de Home.

### Cambios incluidos en esta iteración

- La búsqueda online de alimentos usa el servicio rápido de Open Food Facts y es automática.
- La hoja de cantidad es la misma en todas partes (comida, receta, editar un registro): un campo, la unidad y los atajos, sin duplicados.

### Pendiente de vuestra prueba

- [ ] ¿Se registra una comida de 3–4 alimentos sin dudar qué hacer?
- [ ] ¿Los recientes ahorran tiempo?
- [ ] ¿Funciona la búsqueda online?

---

## Próximas iteraciones (orden propuesto, a decidir)

2. **Recetas, versión simple.** Crear una receta escribiendo los ingredientes como texto ("200 g pollo") y dejar que la app los reconozca. Detalle de receta claro: sin etiquetas mal dibujadas y con un control de raciones que se entienda. Revisar qué funciones sobran.
3. **Bebidas.** Ampliar el agua a bebidas (agua, café, leche, zumo…): todas cuentan como líquido y las que tienen calorías suman al diario.
4. **Importar recetas** (enlaces, documentos), sobre la base de la iteración 2.
5. **Historial y objetivos**: revisar pantallas semanales y mensuales.
