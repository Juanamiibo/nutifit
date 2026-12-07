// NutriFit web preview: an interactive replica of the iOS app, phase by phase.
// Phases 1–4 mirror what is built (same English texts and the same logic, via
// logic.js). Phases 5–9 are proposals, marked as such, to review before building.
(function () {
  'use strict';
  const NF = window.NF;
  const CATALOG = window.NUTRIFIT_CATALOG || [];
  const STORE_KEY = 'nutrifit-preview-v2';
  const BUILT = 9;

  // ---------- Helpers ----------
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const uid = () => Math.random().toString(36).slice(2, 10);
  const today = () => NF.dayKey(new Date());
  const mealName = (id) => (NF.MEALS.find((m) => m.id === id) || {}).name || id;
  const catName = (id) => (NF.CATEGORIES.find((c) => c.id === id) || {}).name || id;
  const methodName = (id) => (NF.METHODS.find((m) => m.id === id) || {}).name || id;
  const initials = (name) => (name.split(' ').filter(Boolean).slice(0, 2).map((w) => w[0]).join('') || '?').toUpperCase();
  const food = (id) => CATALOG.find((f) => f.id === id) || null;
  const P = (n) => state.phase >= n;
  const propTag = (n) => (n > BUILT ? `<span class="prop">Propuesta · F${n}</span>` : '');
  const dateLabel = (k) => NF.dayDate(k).toLocaleDateString('en-US', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' });

  // ---------- Data ----------
  function newProfile(name) {
    return {
      id: uid(), name, createdAt: Date.now(), goal: 'maintenance',
      targets: { kcal: null, p: null, c: null, f: null }, prefs: '', dislikes: '',
      waterOn: false, waterGoal: 2000,
      notif: { meals: false, times: { breakfast: '08:30', lunch: '14:00', snack: '17:30', dinner: '21:00' }, water: false, every: 2, summary: false, summaryTime: '22:00' },
    };
  }
  function ing(text, foodId) {
    const line = NF.parseLine(text);
    return { ...line, food: foodId ? food(foodId) : null };
  }
  function recipeCalc(r) {
    return NF.calculate(r.ingredients.map((i) => ({ line: i, food: i.food })));
  }
  function seed() {
    const juan = newProfile('Juan');
    juan.goal = 'muscleGain'; juan.targets = { kcal: 2600, p: 150, c: 300, f: 80 }; juan.waterOn = true; juan.waterGoal = 2500;
    juan.prefs = 'High protein'; juan.dislikes = 'mushrooms';
    const R = (o) => ({ id: uid(), summary: '', meals: [], prepMinutes: null, prepMethod: null, instructions: '', nutrition: null, nutritionSource: 'manual', calcStatus: null, source: '', notes: '', favorite: false, image: null, createdAt: Date.now(), ...o });
    const lentils = R({
      title: 'Lentejas con chorizo', summary: 'Classic Spanish lentil stew.', meals: ['lunch', 'dinner'], prepMethod: 'thermomix', servings: 4, prepMinutes: 45,
      ingredients: [ing('300 g lentejas', 'usda:172420'), ing('1 chorizo', 'usda:173859'), ing('2 zanahorias', 'usda:170393'), ing('1 cebolla', 'usda:170000'), ing('1 tbsp aceite de oliva', 'usda:171413'), ing('Sal', 'usda:173468')],
      instructions: '1. Pica la cebolla y las zanahorias y sofríelas con el aceite: 5 min / 120 °C / vel. 1.\n2. Añade el chorizo en rodajas y rehoga 3 min / 120 °C / giro inverso / vel. 1.\n3. Incorpora las lentejas lavadas, agua hasta cubrir (unos 900 ml) y sal.\n4. Cocina 35 min / 100 °C / giro inverso / vel. cuchara.\n5. Deja reposar 5 minutos antes de servir.', source: 'Family recipe',
    });
    const oats = R({
      title: 'Overnight oats', meals: ['breakfast', 'snack'], prepMethod: 'noCook', servings: 1, prepMinutes: 5, favorite: true,
      ingredients: [ing('60 g oats', 'usda:173904'), ing('200 ml milk', 'usda:171265'), ing('1 banana', 'usda:173944')],
      instructions: '1. Mix the oats and the milk in a jar.\n2. Slice half of the banana on top.\n3. Close and leave in the fridge overnight (at least 6 hours).\n4. In the morning, add the rest of the banana and stir.',
    });
    const chicken = R({
      title: 'Pollo con arroz', meals: ['lunch', 'dinner'], prepMethod: 'stovetop', servings: 2, prepMinutes: 30,
      instructions: '1. Cook the rice in salted water for 17 minutes and drain.\n2. Cut the chicken into strips and season.\n3. Brown the chicken in the oil over high heat, 6–8 minutes.\n4. Mix with the rice and serve.',
      ingredients: [ing('300 g chicken breast', 'usda:171077'), ing('150 g rice', 'usda:168877'), ing('1 tbsp olive oil', 'usda:171413')],
    });
    const tortilla = R({
      title: 'Tortilla de patatas', meals: ['lunch', 'dinner'], prepMethod: 'stovetop', servings: 4, prepMinutes: 40, favorite: true,
      instructions: '1. Peel and slice the potatoes and onion thinly.\n2. Fry them slowly in the oil for 20 minutes, until soft.\n3. Drain and mix with the beaten eggs and salt.\n4. Cook in a non-stick pan 4 minutes per side, turning with a plate.',
      ingredients: [ing('4 patatas'), ing('6 huevos'), ing('1 cebolla'), ing('100 ml aceite de oliva')],
      nutrition: { values: { kcal: 290, p: 10, c: 20, f: 18 }, basis: 'perServing' }, source: 'https://example.com/tortilla',
    });
    const cream = R({
      title: 'Crema de calabacín', meals: ['dinner'], prepMethod: 'thermomix', servings: 3, prepMinutes: 25,
      instructions: '1. Trocea el puerro y sofríe 5 min / 120 °C / vel. 1.\n2. Añade los calabacines troceados y 300 ml de agua: 20 min / 100 °C / vel. 1.\n3. Añade el quesito y tritura 1 min / vel. 5-10 progresivo.',
      ingredients: [ing('2 calabacines'), ing('1 puerro'), ing('1 quesito')],
      nutrition: { values: { kcal: 450, p: 18, c: 40, f: 22 }, basis: 'wholeRecipe' },
    });
    const salmon = R({
      title: 'Salmón al horno con verduras', meals: ['dinner'], prepMethod: 'oven', servings: 2, prepMinutes: 30,
      ingredients: [ing('300 g salmón', 'usda:175167'), ing('1 calabacín', 'usda:169291'), ing('1 pimiento rojo', 'usda:170108'), ing('1 tbsp aceite de oliva', 'usda:171413')],
      instructions: '1. Preheat the oven to 200 °C.\n2. Cut the vegetables into pieces, season and drizzle with half of the oil.\n3. Roast the vegetables for 10 minutes.\n4. Add the salmon on top with the rest of the oil and roast 12–15 minutes more.',
    });
    const toast = R({
      title: 'Tostadas con aguacate y huevo', meals: ['breakfast', 'dinner'], prepMethod: 'stovetop', servings: 1, prepMinutes: 10,
      ingredients: [ing('2 slices pan integral', 'usda:172688'), ing('1/2 aguacate', 'usda:171705'), ing('1 huevo', 'usda:171287')],
      instructions: '1. Toast the bread.\n2. Mash the avocado with a pinch of salt and spread it.\n3. Fry or poach the egg and place it on top.',
    });
    const fries = R({
      title: 'Patatas en air fryer', meals: ['lunch'], prepMethod: 'airFryer', servings: 2, prepMinutes: 25,
      ingredients: [ing('400 g patatas', 'usda:170026'), ing('1 tbsp aceite de oliva', 'usda:171413'), ing('1 tsp pimentón', 'usda:171329')],
      instructions: '1. Cut the potatoes into wedges and dry them well.\n2. Mix with the oil and paprika.\n3. Air fry at 200 °C for 20 minutes, shaking halfway.',
    });
    const risotto = R({
      title: 'Risotto de champiñones', meals: ['lunch'], prepMethod: 'stovetop', servings: 3, prepMinutes: 35,
      ingredients: [ing('250 g arroz', 'usda:168877'), ing('200 g champiñones', 'usda:169251'), ing('1 cebolla', 'usda:170000'), ing('40 g parmesano', 'usda:171247'), ing('1 l caldo de pollo', 'usda:174536')],
      instructions: '1. Sauté the onion and mushrooms.\n2. Add the rice and toast it for 2 minutes.\n3. Add the hot stock little by little, stirring, for 18 minutes.\n4. Finish with the parmesan off the heat.',
    });
    [lentils, oats, salmon, toast, fries, risotto].forEach((r) => {
      const c = recipeCalc(r);
      r.nutrition = { values: c.total, basis: 'wholeRecipe' }; r.nutritionSource = 'calculated'; r.calcStatus = c.status;
    });
    const s = { phase: BUILT, profiles: [juan], activeId: juan.id, recipes: [lentils, oats, chicken, tortilla, cream, salmon, toast, fries, risotto], diary: [], water: [], notes: {}, creators: [], shared: null, backup: null };
    const log = (p, day, meal, name, source, qty, unit) => {
      const r = NF.logCalc(source, qty, unit);
      s.diary.push({ id: uid(), profileId: p.id, day, meal, name, quantity: qty, unit, source, n: r.n, status: r.status, createdAt: Date.now() });
    };
    const recipeSource = (r) => ({ type: 'recipe', recipeId: r.id, title: r.title, perServing: NF.recipeNutrition(r).perServing, status: r.nutritionSource === 'calculated' ? r.calcStatus : null });
    // Two weeks of example history for Juan, with a few days left empty.
    for (let back = 13; back >= 0; back -= 1) {
      const d = NF.addDays(today(), -back);
      if (back === 4 || back === 9) continue;
      log(juan, d, 'breakfast', 'Overnight oats', recipeSource(oats), 1, 'serving');
      log(juan, d, 'lunch', 'Chicken breast, roasted', { type: 'food', food: food('usda:171477') }, 150 + (back % 3) * 25, 'g');
      log(juan, d, 'lunch', 'Lentejas con chorizo', recipeSource(lentils), back % 2 ? 1 : 1.5, 'serving');
      if (back % 3 !== 1) log(juan, d, 'snack', 'Greek yogurt, nonfat', { type: 'food', food: food('usda:170894') }, 170, 'g');
      if (back !== 0) log(juan, d, 'dinner', 'Tortilla de patatas', recipeSource(tortilla), back % 4 ? 1 : 2, 'serving');
    }
    [250, 500, 330].forEach((ml) => s.water.push({ id: uid(), profileId: juan.id, day: today(), ml, at: Date.now() }));
    return s;
  }
  function load() {
    try {
      const raw = localStorage.getItem(STORE_KEY);
      if (raw) return JSON.parse(raw);
      // Data of the previous preview format is replaced by the new example; notes are kept.
      const old = localStorage.getItem('nutrifit-preview-v1');
      if (old) {
        const fresh = seed();
        fresh.notes = JSON.parse(old).notes || {};
        return fresh;
      }
    } catch (e) { /* storage unavailable: start from the example */ }
    return seed();
  }
  function save() {
    try { localStorage.setItem(STORE_KEY, JSON.stringify(state)); } catch (e) { /* quota or disabled: keep working in memory */ }
  }
  let state = load();

  const ui = {
    tab: 'home',
    stacks: { home: [], recipes: [], diary: [], profile: [] },
    sheets: [],
    dialog: null,
    error: null,
    root: {
      recipes: { search: '', scope: 'all', filters: {} },
      diary: { day: today(), view: 'day' },
      setup: { name: '' },
    },
  };

  const profile = () => state.profiles.find((p) => p.id === state.activeId) || null;
  const entriesOn = (day) => state.diary.filter((e) => e.profileId === state.activeId && e.day === day).sort((a, b) => a.createdAt - b.createdAt);
  const recipe = (id) => state.recipes.find((r) => r.id === id) || null;

  // ---------- Small views ----------
  const ICON = {
    home: '<path d="M4 11l8-7 8 7v9h-5v-6H9v6H4z"/>',
    recipes: '<path d="M5 4h11a3 3 0 013 3v13H8a3 3 0 01-3-3zM5 17a3 3 0 013-3h11"/>',
    diary: '<path d="M6 3h12v18H6zM9 8h6M9 12h6M9 16h4"/>',
    profile: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0116 0"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    star: '<path d="M12 3l2.8 5.8 6.2.9-4.5 4.4 1 6.2L12 17.4 6.5 20.3l1-6.2L3 9.7l6.2-.9z"/>',
    more: '<circle cx="6" cy="12" r="1.6"/><circle cx="12" cy="12" r="1.6"/><circle cx="18" cy="12" r="1.6"/>',
    filter: '<path d="M4 6h16M7 12h10M10 18h4"/>',
    back: '<path d="M15 5l-7 7 7 7"/>',
    chevron: '<path d="M9 5l7 7-7 7"/>',
    check: '<path d="M5 12l5 5 9-10"/>',
    link: '<path d="M10 14a4 4 0 005.7 0l3-3a4 4 0 00-5.7-5.7l-1 1M14 10a4 4 0 00-5.7 0l-3 3a4 4 0 005.7 5.7l1-1"/>',
    warn: '<path d="M12 4l9 16H3zM12 10v4M12 17v.5"/>',
    left: '<path d="M15 5l-7 7 7 7"/>',
    right: '<path d="M9 5l7 7-7 7"/>',
    import: '<path d="M12 4v11M7 10l5 5 5-5M5 20h14"/>',
    drop: '<path d="M12 3s6 7 6 11a6 6 0 01-12 0c0-4 6-11 6-11z"/>',
  };
  const icon = (name, cls = '') => `<svg class="ic ${cls}" viewBox="0 0 24 24" aria-hidden="true">${ICON[name]}</svg>`;
  const btn = (label, action, data = {}, cls = '') => `<button class="${cls}" data-a="${action}"${Object.entries(data).map(([k, v]) => ` data-${k}="${esc(v)}"`).join('')}>${label}</button>`;
  const section = (header, rows, footer = '', cls = '') => `<section class="sec ${cls}">${header ? `<h3>${header}</h3>` : ''}<div class="group">${rows}</div>${footer ? `<p class="foot">${footer}</p>` : ''}</section>`;
  const row = (inner, action = null, data = {}, chevron = false) => action
    ? `<button class="row" data-a="${action}"${Object.entries(data).map(([k, v]) => ` data-${k}="${esc(v)}"`).join('')}><span class="grow">${inner}</span>${chevron ? icon('chevron', 'chev') : ''}</button>`
    : `<div class="row"><span class="grow">${inner}</span></div>`;
  const labeled = (label, value) => `<div class="row lab"><span>${label}</span><span class="val">${value}</span></div>`;
  const field = (b, value, ph = '', attrs = '') => `<input class="tf" data-b="${b}" value="${esc(value)}" placeholder="${esc(ph)}" ${attrs}>`;
  const numRow = (label, unit, b, value, live = '') => `<label class="row lab"><span>${label}</span><span class="num"><input class="tf r" inputmode="decimal" data-b="${b}" value="${esc(value)}" placeholder="–" ${live ? `data-live="${live}"` : ''}><em>${unit}</em></span></label>`;
  const seg = (b, value, options, live = false) => `<div class="seg">${options.map(([v, l]) => `<button class="${v === value ? 'on' : ''}" data-a="segment" data-b="${b}" data-v="${esc(v)}"${live ? ' data-r="1"' : ''}>${l}</button>`).join('')}</div>`;
  const select = (b, value, options) => `<select class="tf r" data-b="${b}">${options.map(([v, l]) => `<option value="${esc(v)}"${String(v) === String(value) ? ' selected' : ''}>${esc(l)}</option>`).join('')}</select>`;
  const empty = (title, text, action = '') => `<div class="empty"><div class="emptyIcon">${icon('recipes')}</div><h2>${title}</h2><p>${text}</p>${action}</div>`;

  function nav({ title, large = true, back = null, left = '', right = '', under = '' }) {
    return `<header class="nav ${large ? 'large' : ''}">
      <div class="navbar"><div class="nl">${back ? btn(`${icon('back')}<span>${esc(back)}</span>`, 'back', {}, 'navback') : left}</div>
      <div class="nt">${large ? '' : esc(title)}</div><div class="nr">${right}</div></div>
      ${large ? `<h1 class="lt">${esc(title)}</h1>` : ''}${under}</header>`;
  }
  function sheetNav(title, left, right) {
    return `<header class="nav sheetnav"><div class="navbar"><div class="nl">${left}</div><div class="nt">${esc(title)}</div><div class="nr">${right}</div></div></header>`;
  }

  // ---------- Nutrition views ----------
  function summaryCard(s, p) {
    const t = P(5) && p ? p.targets : null;
    const macro = (name, g, color, target) => `<div class="macro"><b style="color:${color}">${name}</b><span>${NF.grams(g)}</span>${target ? `<i class="bar"><i style="width:${Math.min(100, (g / target) * 100)}%;background:${color}"></i></i><small>of ${NF.grams(target)}</small>` : ''}</div>`;
    let ring = '';
    if (t && t.kcal) {
      const frac = Math.min(1, s.total.kcal / t.kcal); const C = 2 * Math.PI * 34;
      ring = `<svg class="ring" viewBox="0 0 80 80"><circle cx="40" cy="40" r="34" class="rt"/><circle cx="40" cy="40" r="34" class="rv" stroke-dasharray="${C * frac} ${C}" transform="rotate(-90 40 40)"/></svg>`;
    }
    return `<div class="card">
      <div class="kcalrow">${ring}<div><div class="big"><span>${NF.kcal(s.total.kcal).replace(' kcal', '')}</span><em>kcal</em></div>
      ${t && t.kcal ? `<div class="sub">${NF.kcal(Math.max(0, t.kcal - s.total.kcal))} left of ${NF.kcal(t.kcal)} ${propTag(5)}</div>` : ''}</div></div>
      <div class="macros">${macro('Protein', s.total.p, 'var(--blue)', t && t.p)}${macro('Carbs', s.total.c, 'var(--orange)', t && t.c)}${macro('Fat', s.total.f, 'var(--pink)', t && t.f)}</div>
      ${s.partial ? `<p class="note warn">${icon('warn')} Includes recipes with missing ingredient data: real values are higher.</p>` : s.estimated ? '<p class="note">Some amounts use average weights.</p>' : ''}
    </div>`;
  }
  function entryRow(e) {
    return row(`<span class="two"><span><span class="t">${esc(e.name)}</span><small>${esc(NF.amountText(e.quantity, e.unit))}</small></span>
      <span class="end"><span>${e.status === 'estimated' ? '≈ ' : ''}${NF.kcal(e.n.kcal)}</span>${e.status === 'partial' ? '<small class="orange">Partial</small>' : ''}</span></span>`, 'editEntry', { id: e.id });
  }

  // ---------- Screens ----------
  function setupScreen() {
    return `<div class="screen">${nav({ title: 'Welcome to NutriFit' })}<div class="content">
      ${section('Create Your Profile', `<div class="row">${field('setup.name', ui.root.setup.name, 'Your name')}</div>`, 'Your diary, goals and water records are private to your profile. The recipe library is shared.')}
      ${section('', btn('Continue', 'createFirstProfile', {}, 'row center accent'))}</div></div>`;
  }
  function pending(title, text) {
    return `<div class="empty"><div class="emptyIcon">${icon('diary')}</div><h2>${title}</h2><p>${text}</p></div>`;
  }

  function homeScreen() {
    const p = profile();
    if (!P(4)) return `<div class="screen">${nav({ title: `Hi, ${p.name}` })}<div class="content">${pending('Today', 'Your daily calories, macronutrients and water will appear here once the diary is available.')}</div></div>`;
    const entries = entriesOn(today()); const s = NF.daySummary(entries);
    const meals = NF.MEALS.map((m) => {
      const es = entries.filter((e) => e.meal === m.id);
      return `<div class="row"><span class="grow"><span class="t b">${m.name}</span><small class="ell">${es.length ? esc(es.map((e) => e.name).join(', ')) : 'Nothing logged'}</small></span>
        ${es.length ? `<span class="kc">${NF.kcal(s.byMeal[m.id].kcal)}</span>` : ''}${btn(icon('plus'), 'openAdd', { meal: m.id }, 'circle')}</div>`;
    }).join('');
    let water = '';
    if (P(8) && p.waterOn) {
      const ml = state.water.filter((w) => w.profileId === p.id && w.day === today()).reduce((a, w) => a + w.ml, 0);
      water = section(`Water ${propTag(8)}`, `<div class="row col"><div class="waterline"><b>${ml.toLocaleString('en-US')} ml</b><span>of ${p.waterGoal.toLocaleString('en-US')} ml</span></div>
        <i class="bar wide"><i style="width:${Math.min(100, (ml / p.waterGoal) * 100)}%;background:var(--cyan)"></i></i>
        <div class="chips">${[250, 330, 500].map((v) => btn(`+${v} ml`, 'addWater', { ml: v }, 'chip')).join('')}</div></div>`
        + state.water.filter((w) => w.profileId === p.id && w.day === today()).map((w) => `<div class="row"><span class="grow">${w.ml} ml <small class="muted">${new Date(w.at).toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' })}</small></span>${btn('Remove', 'removeWater', { id: w.id }, 'link red')}</div>`).join(''),
        'Logged too much? Remove that record. Water is tracked apart from calories.');
    }
    return `<div class="screen">${nav({ title: `Hi, ${p.name}`, right: btn(icon('plus'), 'openAdd', { meal: NF.suggestedMeal() }, 'icon') })}<div class="content">
      ${section('', summaryCard(s, p))}${P(5) ? nextMealHTML(p, entries, s) : ''}${water}${section("Today's Meals", meals)}</div></div>`;
  }

  function nextMealHTML(p, entries, s) {
    const t = p.targets;
    const logged = new Set(entries.map((e) => e.meal));
    const meal = NF.upcomingMeal(new Date(), logged);
    if (!meal) return section('', '<div class="row muted">All meals are logged for today.</div>');
    const remainingMeals = NF.MEALS.map((m) => m.id).filter((m) => !logged.has(m));
    let rows = btn(`${icon('plus')} Add ${mealName(meal)}`, 'openAdd', { meal }, 'row accent left b');
    let foot = '';
    if (!t.kcal) rows += '<div class="row muted small">Set your daily targets in Profile to get recipe ideas for this meal.</div>';
    else {
      const budget = NF.mealBudget(meal, remainingMeals, t, s.total);
      const disliked = NF.prefItems(p.dislikes);
      const candidates = state.recipes.map((r) => {
        const n = NF.recipeNutrition(r); if (!n) return null;
        return { id: r.id, title: r.title, perServing: n.perServing, meals: r.meals, disliked: NF.dislikedMatches(disliked, recipeTexts(r)) };
      }).filter(Boolean);
      const list = NF.suggest(meal, budget, t, candidates);
      rows += list.length ? list.map((x) => row(`<span class="two"><span><span>${esc(x.title)}</span><small>${esc(NF.amountText(x.servings, 'serving'))} · ${esc(NF.summary(x.n))}</small></span><span class="end"><small class="${x.fit >= 0.75 ? 'green' : ''}">${x.fit >= 0.75 ? 'Good fit' : 'Close fit'}</small></span></span>`, 'logSuggestion', { id: x.id, meal, servings: x.servings })).join('')
        : '<div class="row muted small">No recipe in the library fits what is left for this meal.</div>';
      foot = `About ${NF.kcal(budget.kcal)} fits what is left of your targets.`;
    }
    return section(`Next: ${mealName(meal)}`, rows, foot);
  }
  const recipeTexts = (r) => r.ingredients.flatMap((i) => [i.name, ...(i.food ? [i.food.name, ...i.food.aliases] : [])]);

  function recipesScreen() {
    if (!P(2)) return `<div class="screen">${nav({ title: 'Recipes' })}<div class="content">${pending('Recipe Library', 'Creating, searching and filtering recipes is the next feature to be built.')}</div></div>`;
    const f = ui.root.recipes; const active = Object.values(f.filters).filter((v) => v != null && v !== '').length;
    const scopes = [['all', 'All'], ['favorites', 'Favorites'], ...NF.MEALS.map((m) => [m.id, m.name])];
    const under = `<div class="search"><input type="search" data-b="recipes.search" data-ctx="root" value="${esc(f.search)}" placeholder="Search recipes or ingredients" data-live="recipeList"></div>
      <div class="scopes">${scopes.map(([id, name]) => btn(name, 'scope', { v: id }, f.scope === id ? 'on' : '')).join('')}</div>`;
    const right = `${P(7) ? btn(icon('import'), 'openImport', {}, 'icon') : ''}${btn(icon('plus'), 'openEditor', {}, 'icon')}`;
    const left = btn(`${icon('filter')}${active ? `<span class="badge">${active}</span>` : ''}`, 'openFilters', {}, 'icon');
    return `<div class="screen">${nav({ title: 'Recipes', left, right, under })}<div class="content"><div data-live="recipeList">${recipeList()}</div></div></div>`;
  }
  function recipeList() {
    const f = ui.root.recipes;
    if (!state.recipes.length) return empty('No Recipes Yet', 'Recipes you add are kept in a library for both profiles.', btn('New Recipe', 'openEditor', {}, 'pill'));
    const list = NF.filterRecipes(state.recipes, { search: f.search, scope: f.scope, ...f.filters });
    if (!list.length) return empty('No Matching Recipes', 'Try a different search, meal or filter.', Object.keys(f.filters).length ? btn('Clear Filters', 'clearFilters', {}, 'pill') : '');
    const hidden = P(5) ? list.filter((r) => dislikedIn(r)) : [];
    const shown = f.showDisliked ? list : list.filter((r) => !hidden.includes(r));
    const toggleRow = hidden.length ? section('', btn(f.showDisliked ? "Hide recipes with foods you don't like" : `Show ${hidden.length} hidden ${hidden.length === 1 ? 'recipe' : 'recipes'} with foods you don't like`, 'toggleDisliked', {}, 'row accent left'), "Set in Profile › Foods I Don't Like.") : '';
    return section('', shown.map((r) => {
      const n = NF.recipeNutrition(r); const parts = [];
      if (n) { parts.push(NF.kcal(n.perServing.kcal)); parts.push(`${NF.grams(n.perServing.p)} protein`); if (P(3) && r.nutritionSource === 'calculated' && r.calcStatus === 'partial') parts.push('Partial'); } else parts.push('No nutrition data');
      if (r.prepMinutes != null) parts.push(`${r.prepMinutes} min`);
      const dislike = P(5) && dislikedIn(r);
      return row(`<span class="two"><span><span class="t b">${esc(r.title)}</span>${r.meals.length ? `<small class="accentText">${esc(NF.mealTagText(r.meals))}</small>` : ''}<small>${esc(parts.join(' · '))}</small>${dislike ? `<small class="orange">Contains ${esc(dislike)} · a food you don't like</small>` : ''}</span>${r.favorite ? `<span class="fav">${icon('star')}</span>` : ''}</span>`, 'openRecipe', { id: r.id }, true);
    }).join('')) + toggleRow;
  }
  function dislikedIn(r) {
    const p = profile(); if (!p || !p.dislikes) return '';
    return NF.dislikedMatches(NF.prefItems(p.dislikes), recipeTexts(r)).join(', ');
  }

  function recipeDetail(id) {
    const r = recipe(id);
    if (!r) return `<div class="screen">${nav({ title: '', large: false, back: 'Recipes' })}<div class="content">${empty('Recipe Not Found', 'It may have been deleted.')}</div></div>`;
    const right = `${btn(icon('star', r.favorite ? 'filled' : ''), 'toggleFav', { id }, 'icon gold')}${btn(icon('more'), 'recipeMenu', { id }, 'icon')}`;
    const n = NF.recipeNutrition(r);
    const info = [labeled('Meals', r.meals.length ? NF.mealTagText(r.meals) : 'Not set'), r.prepMethod ? labeled('Method', methodName(r.prepMethod)) : '', labeled('Servings', r.servings), r.prepMinutes != null ? labeled('Preparation Time', `${r.prepMinutes} min`) : ''].join('');
    let html = '';
    if (r.image) html += `<div class="hero"><img src="${esc(r.image)}" alt=""></div>`;
    html += section('', `<div class="row col"><span class="title2">${esc(r.title)}</span>${r.summary ? `<span class="muted">${esc(r.summary)}</span>` : ''}</div>${info}`);
    if (P(4)) html += section('', n ? btn(`${icon('plus')} Add to Diary`, 'addRecipeToDiary', { id }, 'row accent left') : '<div class="row"><span class="muted small">Add nutrition values to log this recipe in the diary.</span></div>');
    if (n) {
      const g = (a, b, c) => `<div class="grow3"><span>${a}</span><b>${b}</b><span class="muted">${c}</span></div>`;
      const foot = P(3) && r.nutritionSource === 'calculated' && r.calcStatus
        ? `Calculated from ingredients · ${NF.STATUS[r.calcStatus].name}. ${NF.STATUS[r.calcStatus].text}`
        : r.nutrition.basis === 'perServing' ? 'Entered per serving.' : 'Entered for the whole recipe.';
      html += section('Nutrition', `<div class="row col grid3"><div class="grow3 head"><span></span><b>Per Serving</b><span>Whole Recipe</span></div>
        ${g('Calories', NF.kcal(n.perServing.kcal), NF.kcal(n.total.kcal))}${g('Protein', NF.grams(n.perServing.p), NF.grams(n.total.p))}
        ${g('Carbohydrates', NF.grams(n.perServing.c), NF.grams(n.total.c))}${g('Fat', NF.grams(n.perServing.f), NF.grams(n.total.f))}</div>`, foot);
    } else html += section('Nutrition', '<div class="row"><span class="muted">Not entered</span></div>');
    if (P(3)) {
      const c = recipeCalc(r);
      if (c) {
        const applied = r.nutritionSource === 'calculated' && n && JSON.stringify(r.nutrition.values) === JSON.stringify(c.total) && r.calcStatus === c.status;
        const color = { complete: 'green', estimated: 'blue', partial: 'orange' }[c.status];
        html += section('Calculated from Ingredients',
          labeled('Status', `<span class="${color}">${NF.STATUS[c.status].name}</span>`)
          + labeled('Per Serving', NF.summary(NF.scale(c.total, 1 / Math.max(1, r.servings))))
          + labeled('Whole Recipe', NF.summary(c.total))
          + (c.pendingCount ? `<div class="row"><span class="orange">${c.pendingCount} of ${c.results.length} ingredients pending.</span></div>` : '')
          + (!applied && c.pendingCount < c.results.length ? btn('Use Calculated Values', 'useCalc', { id }, 'row accent left') : ''),
          NF.STATUS[c.status].text);
      }
    }
    const ingRows = r.ingredients.length ? r.ingredients.map((i, idx) => {
      if (!P(3)) return row(esc(NF.lineText(i)));
      const res = NF.ingredientNutrition(i, i.food);
      const preview = !i.food ? `<small class="muted">${icon('link')} Tap to match a food</small>`
        : `<small class="muted">${esc(i.food.name)}</small>${res.pending ? `<small class="orange">${icon('warn')} ${esc(NF.pendingMessage(res.pending))}</small>` : `<small class="accentText">${res.est ? '≈' : '='} ${NF.kcal(res.n.kcal)} for this ingredient</small>`}`;
      return row(`<span class="col"><span>${esc(NF.lineText(i))}</span>${preview}</span>`, 'openLink', { id, i: idx });
    }).join('') : '<div class="row"><span class="muted">No ingredients</span></div>';
    html += section('Ingredients', ingRows, P(3) && r.ingredients.length ? 'Tap an ingredient to match it to a food.' : '');
    if (r.instructions) html += section('Instructions', `<div class="row pre">${esc(r.instructions)}</div>`);
    if (r.notes) html += section('Notes', `<div class="row pre">${esc(r.notes)}</div>`);
    if (r.source) html += section('Source', `<div class="row">${/^https?:\/\//i.test(r.source) ? `<a href="${esc(r.source)}" target="_blank" rel="noopener">${esc(r.source)}</a>` : esc(r.source)}</div>`);
    return `<div class="screen">${nav({ title: r.title, large: false, back: 'Recipes', right })}<div class="content">${html}</div></div>`;
  }

  function diaryScreen() {
    if (!P(4)) return `<div class="screen">${nav({ title: 'Diary', large: false })}<div class="content">${pending('Food Diary', 'Logging breakfast, lunch, snack and dinner will be available after the nutrition engine.')}</div></div>`;
    const d = ui.root.diary;
    const iso = (k) => `${Math.floor(k / 10000)}-${String(Math.floor(k / 100) % 100).padStart(2, '0')}-${String(k % 100).padStart(2, '0')}`;
    let under = '';
    if (P(6)) under += `<div class="segwrap">${seg('diary.view', d.view, [['day', 'Day'], ['week', 'Week'], ['month', 'Month']])}</div>`;
    if (d.view === 'day' || !P(6)) {
      under += `<div class="daynav">${btn(icon('left'), 'day', { n: -1 }, 'icon')}<input type="date" class="date" data-b="diary.dayISO" data-ctx="root" value="${iso(d.day)}">
        ${d.day !== today() ? btn('Today', 'today', {}, 'link') : ''}${btn(icon('right'), 'day', { n: 1 }, 'icon')}</div>`;
    }
    const body = (d.view !== 'day' && P(6)) ? historyView(d.view) : dayView(d.day);
    return `<div class="screen">${nav({ title: 'Diary', large: false, under })}<div class="content">${body}</div></div>`;
  }
  function dayView(day) {
    const entries = entriesOn(day); const s = NF.daySummary(entries);
    return section('', summaryCard(s, profile())) + NF.MEALS.map((m) => {
      const rows = entries.filter((e) => e.meal === m.id).map(entryRow).join('') + btn(`${icon('plus')} Add to ${m.name}`, 'openAdd', { meal: m.id, day }, 'row accent left');
      return section(`<span>${m.name}</span><span>${NF.kcal(s.byMeal[m.id].kcal)}</span>`, rows, '', 'split');
    }).join('');
  }
  function historyView(view) {
    const p = profile(); const n = view === 'week' ? 7 : 30; const d = ui.root.diary;
    const metric = d.metric || 'kcal';
    const metricName = { kcal: 'Calories', p: 'Protein', c: 'Carbs', f: 'Fat' }[metric];
    const fmt = (v) => (metric === 'kcal' ? NF.kcal(v) : NF.grams(v));
    const days = Array.from({ length: n }, (_, i) => NF.addDays(today(), i - n + 1));
    const totals = days.map((k) => { const es = entriesOn(k); return es.length ? NF.daySummary(es) : null; });
    const logged = totals.filter(Boolean);
    const avg = logged.length ? NF.scale(NF.total(logged.map((t) => t.total)), 1 / logged.length) : null;
    const goal = p.targets[metric];
    const max = Math.max(goal || 0, ...logged.map((t) => t.total[metric]), 1) * 1.1;
    const W = 340; const H = 170; const bw = (W - 30) / n;
    const bars = totals.map((t, i) => {
      const x = 28 + i * bw;
      if (!t) return `<rect x="${x + bw * 0.2}" y="${H - 22}" width="${bw * 0.6}" height="2" class="gap"/>`;
      const h = ((H - 30) * t.total[metric]) / max;
      const dim = d.selected && d.selected !== days[i] ? ' style="opacity:.35"' : '';
      return `<rect data-a="selectBar" data-day="${days[i]}" x="${x + bw * 0.1}" y="${H - 20 - h}" width="${bw * 0.8}" height="${h}" rx="${Math.min(4, bw / 4)}" class="${t.partial ? 'barp' : 'barv'}"${dim}/>`;
    }).join('');
    const gy = goal ? H - 20 - ((H - 30) * goal) / max : null;
    const labels = days.map((k, i) => (n === 7 || i % 5 === 4 || i === n - 1) ? `<text x="${28 + i * bw + bw / 2}" y="${H - 5}" text-anchor="middle">${n === 7 ? NF.dayDate(k).toLocaleDateString('en-US', { weekday: 'narrow' }) : NF.dayDate(k).getDate()}</text>` : '').join('');
    const svg = `<svg class="chart" viewBox="0 0 ${W} ${H}">${gy !== null ? `<line x1="24" x2="${W}" y1="${gy}" y2="${gy}" class="goal"/><text x="${W - 2}" y="${gy - 4}" text-anchor="end" class="gl">Target ${fmt(goal)}</text>` : ''}${bars}${labels}</svg>`;
    const inGoal = goal ? logged.filter((t) => Math.abs(t.total[metric] - goal) <= goal * 0.1).length : null;
    const picker = `<div class="row">${seg('diary.metric', metric, [['kcal', 'Calories'], ['p', 'Protein'], ['c', 'Carbs'], ['f', 'Fat']])}</div>`;
    let detail;
    const si = d.selected ? days.indexOf(d.selected) : -1;
    if (si >= 0) {
      const t = totals[si];
      detail = section(NF.dayDate(d.selected).toLocaleDateString('en-US', { weekday: 'long', day: 'numeric', month: 'long' }),
        (t ? [labeled('Calories', NF.kcal(t.total.kcal)), labeled('Protein', NF.grams(t.total.p)), labeled('Carbohydrates', NF.grams(t.total.c)), labeled('Fat', NF.grams(t.total.f)), labeled('Entries', t.count)].join('') : '<div class="row muted">No entries this day.</div>')
        + btn('Open This Day', 'openDay', { day: d.selected }, 'row accent left') + btn('Show Averages', 'clearBar', {}, 'row accent left'));
    } else {
      detail = section('Daily Average (logged days only)', avg ? [labeled('Calories', NF.kcal(avg.kcal)), labeled('Protein', NF.grams(avg.p)), labeled('Carbohydrates', NF.grams(avg.c)), labeled('Fat', NF.grams(avg.f)), goal ? labeled('Days within 10% of target', `${inGoal} of ${logged.length}`) : ''].join('') : '<div class="row muted">No data in this period.</div>');
    }
    const list = days.slice().reverse().map((k) => { const i = days.indexOf(k); const t = totals[i];
      return row(`<span class="two"><span>${NF.dayDate(k).toLocaleDateString('en-US', { weekday: 'short', day: 'numeric', month: 'short' })}</span><span class="${t ? '' : 'muted'}">${t ? fmt(t.total[metric]) : 'No entries'}</span></span>`, 'openDay', { day: k }); }).join('');
    return section(`${metricName} · last ${n} days`, picker + `<div class="row col">${svg}</div>`, `${logged.length} of ${n} days logged. Tap a bar to see that day. Days without entries are gaps, not 0.`)
      + detail + section('Days', list);
  }

  function profileScreen() {
    const p = profile();
    const head = `<div class="row phead"><span class="avatar">${esc(initials(p.name))}</span><span class="grow col"><span class="title3">${esc(p.name)}</span><span class="muted small">This iPhone</span></span>${btn('Edit', 'renameProfile', { id: p.id }, 'link')}</div>`;
    let html = section('', head, 'Your diary, goals and water records stay private on this iPhone. The recipe library is shared.');
    if (P(5)) {
      const goalNames = { muscleGain: 'Muscle Gain', maintenance: 'Maintenance', weightLoss: 'Weight Loss' };
      const t = p.targets; const tv = (v, u) => (v ? `${v.toLocaleString('en-US')} ${u}` : 'Not set');
      const dis = NF.prefItems(p.dislikes);
      html += section('Goals & Preferences', labeled('Goal', goalNames[p.goal]) + labeled('Calories', tv(t.kcal, 'kcal')) + labeled('Protein', tv(t.p, 'g')) + labeled('Carbohydrates', tv(t.c, 'g')) + labeled('Fat', tv(t.f, 'g'))
        + labeled('Preferences', esc(p.prefs || 'None')) + labeled("Foods I Don't Like", dis.length ? esc(dis.join(' · ')) : 'None') + btn(`${icon('link')} Edit Goals & Preferences`, 'openGoals', {}, 'row accent left'),
        'Personal reference values that you enter; you can change them at any time.');
    }
    if (P(8)) {
      html += section(`Water ${propTag(8)}`, toggle('Track Water', 'profile.waterOn', p.waterOn) + (p.waterOn ? numRow('Daily Goal', 'ml', 'profile.waterGoal', p.waterGoal) : ''));
      const n = p.notif;
      html += section(`Notifications ${propTag(8)}`,
        toggle('Meal Reminders', 'notif.meals', n.meals) + (n.meals ? NF.MEALS.map((m) => `<label class="row lab"><span>${m.name}</span><input type="time" class="tf r" data-b="notif.times.${m.id}" value="${n.times[m.id]}"></label>`).join('') : '')
        + toggle('Water Reminders', 'notif.water', n.water) + (n.water ? `<label class="row lab"><span>Every</span>${select('notif.every', n.every, [[1, '1 hour'], [2, '2 hours'], [3, '3 hours']])}</label>` : '')
        + toggle('Daily Summary', 'notif.summary', n.summary) + (n.summary ? `<label class="row lab"><span>Time</span><input type="time" class="tf r" data-b="notif.summaryTime" value="${n.summaryTime}"></label>` : ''),
        'Local notifications on this iPhone, only with your permission. They are prepared in advance, so the daily summary says “Review your day” rather than exact totals.');
    }
    if (P(9)) {
      const sh = state.shared;
      html += section(`Shared Recipe Library ${propTag(9)}`, sh
        ? labeled('Folder', 'iCloud Drive › NutriFit Recipes') + labeled('Last Sync', new Date(sh.lastSync).toLocaleString('en-US', { hour: '2-digit', minute: '2-digit', day: 'numeric', month: 'short' })) + labeled('Result', sh.pending ? sh.pending + ' sent' : 'Up to date') + btn('Sync Now', 'syncNow', {}, 'row accent left') + btn('Show Example Conflict', 'showConflict', {}, 'row accent left')
        : btn('Choose Shared Folder…', 'chooseFolder', {}, 'row accent left'),
        'Create a folder in iCloud Drive, share it with the other Apple ID from the Files app, then choose it here on both iPhones. Only recipes are written there — never diaries, goals or water.');
      html += section(`Backup ${propTag(9)}`, labeled('Last Backup', state.backup ? new Date(state.backup).toLocaleString('en-US', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : 'Never') + btn('Back Up Now', 'backupNow', {}, 'row accent left') + btn('Restore from Backup…', 'restoreBackup', {}, 'row accent left'),
        'A file with your profile, goals, diary, water and the recipe library. Save it in a private iCloud Drive folder. Syncing is not a backup: a deletion is shared like any other change.');
    }
    html += section('', btn('Delete Profile', 'deleteMyProfile', {}, 'row red center'));
    return `<div class="screen">${nav({ title: 'Profile' })}<div class="content">${html}</div></div>`;
  }
  const labeledInner = (a, b) => `<span class="two"><span>${a}</span><span class="muted">${b}</span></span>`;
  const toggle = (label, b, on) => `<label class="row lab"><span>${label}</span><input type="checkbox" class="switch" data-b="${b}" data-r="1" ${on ? 'checked' : ''}></label>`;

  // ---------- Sheets ----------
  function profileEditorSheet(s) {
    return `${sheetNav(s.mode === 'create' ? 'New Profile' : 'Rename Profile', btn('Cancel', 'closeSheet', {}, 'link'), btn('Save', 'saveProfile', {}, 'link b'))}
      <div class="content">${section('', `<div class="row">${field('name', s.d.name, 'Name')}</div>`)}</div>`;
  }
  function editorSheet(s) {
    const d = s.d;
    return `${sheetNav(s.mode === 'create' ? 'New Recipe' : 'Edit Recipe', btn('Cancel', 'closeSheet', {}, 'link'), btn('Save', 'saveRecipe', {}, 'link b'))}
    <div class="content">
      ${s.imported ? `<p class="banner">Imported — review every field before saving. ${propTag(7)}</p>` : ''}
      ${section('', `<div class="row">${field('title', d.title, 'Title', 'class="tf b"')}</div><div class="row"><textarea class="ta" rows="2" data-b="summary" placeholder="Description">${esc(d.summary)}</textarea></div>`)}
      ${section('Details', `<div class="row col"><span>Meals</span><div class="chips">${NF.MEALS.map((m) => btn(m.name, 'toggleTag', { v: m.id }, `chip ${d.meals.includes(m.id) ? 'on' : ''}`)).join('')}</div></div>
        <label class="row lab"><span>Method</span>${select('prepMethod', d.prepMethod, [['', 'None'], ...NF.METHODS.map((m) => [m.id, m.name])])}</label>
        <div class="row lab"><span>Servings: ${d.servings}</span><span class="stepper">${btn('−', 'servings', { n: -1 })}${btn('+', 'servings', { n: 1 })}</span></div>
        ${numRow('Preparation Time', 'min', 'prep', d.prep)}`)}
      ${section('Nutrition', `<div class="row">${seg('basis', d.basis, [['perServing', 'Per Serving'], ['wholeRecipe', 'Whole Recipe']], true)}</div>
        ${numRow('Calories', 'kcal', 'kcal', d.kcal, 'editorFoot')}${numRow('Protein', 'g', 'p', d.p, 'editorFoot')}${numRow('Carbohydrates', 'g', 'c', d.c, 'editorFoot')}${numRow('Fat', 'g', 'f', d.f, 'editorFoot')}`,
        `<span data-live="editorFoot">${editorFoot()}</span>`)}
      ${section('Ingredients', `<div class="row"><textarea class="ta" rows="5" data-b="ingredients" placeholder="200 g chickpeas">${esc(d.ingredients)}</textarea></div>`, 'One per line, for example “200 g chickpeas” or “2 eggs”.')}
      ${section('Instructions', `<div class="row"><textarea class="ta" rows="4" data-b="instructions">${esc(d.instructions)}</textarea></div>`)}
      ${section('Photo', `${d.image ? `<div class="hero small"><img src="${esc(d.image)}" alt=""></div>` : ''}<label class="row accent left filebtn">${icon('plus')} ${d.image ? 'Change Photo' : 'Add Photo'}<input type="file" accept="image/*" data-file="photo" hidden></label>${d.image ? btn('Remove Photo', 'removePhoto', {}, 'row red left') : ''}`)}
      ${section('More', `<div class="row">${field('source', d.source, 'Source (link or name)')}</div><div class="row"><textarea class="ta" rows="2" data-b="notes" placeholder="Notes">${esc(d.notes)}</textarea></div>${toggle('Favorite', 'favorite', d.favorite)}`)}
    </div>`;
  }
  function editorFoot() {
    const s = topSheet(); if (!s || s.type !== 'editor') return '';
    try {
      const nut = formNutrition(s.d);
      if (!nut) return "Enter all four values, or leave them empty if you don't know them.";
      return nut.basis === 'perServing' ? `Whole recipe (${s.d.servings} servings): ${NF.summary(NF.scale(nut.values, s.d.servings))}` : `Per serving: ${NF.summary(NF.scale(nut.values, 1 / s.d.servings))}`;
    } catch (e) { return "Enter all four values, or leave them empty if you don't know them."; }
  }
  function filtersSheet(s) {
    const d = s.d;
    return `${sheetNav('Filters', btn('Cancel', 'closeSheet', {}, 'link'), btn('Apply', 'applyFilters', {}, 'link b'))}<div class="content">
      ${section('', `<label class="row lab"><span>Method</span>${select('prepMethod', d.prepMethod, [['', 'Any'], ...NF.METHODS.map((m) => [m.id, m.name])])}</label>${numRow('Max Preparation Time', 'min', 'maxPrep', d.maxPrep)}`)}
      ${section('Per Serving', numRow('Max Calories', 'kcal', 'maxKcal', d.maxKcal) + numRow('Min Protein', 'g', 'minProtein', d.minProtein) + numRow('Max Carbohydrates', 'g', 'maxCarbs', d.maxCarbs) + numRow('Max Fat', 'g', 'maxFat', d.maxFat),
        'Recipes without nutrition data or preparation time are hidden while a filter on that value is set.')}
      ${section('', btn('Clear All Filters', 'clearFilterFields', {}, 'row red center'))}</div>`;
  }
  function duplicateSheet(s) {
    const rows = (r) => {
      const n = NF.recipeNutrition(r);
      return `<div class="row"><span class="t b">${esc(r.title)}</span></div>${labeled('Meals', r.meals && r.meals.length ? NF.mealTagText(r.meals) : '–')}${labeled('Servings', r.servings)}${labeled('Calories per Serving', n ? NF.kcal(n.perServing.kcal) : '–')}${r.ingredients.length ? `<div class="row col"><span class="muted">Ingredients</span><span>${esc(r.ingredients.map((i) => i.name).join(', '))}</span></div>` : ''}`;
    };
    return `${sheetNav('Possible Duplicate', btn('Keep Editing', 'closeSheet', {}, 'link'), btn('Save Anyway', 'saveAnyway', {}, 'link b'))}<div class="content">
      ${section('', `<div class="row">This recipe looks similar to ${s.matches.length === 1 ? 'one' : 'some'} already in the library. Compare them and decide whether to save yours anyway.</div>`)}
      ${s.matches.map((m) => section('Existing Recipe', rows(recipe(m)))).join('')}${section('Your Recipe', rows(s.draft))}</div>`;
  }
  function linkSheet(s) {
    const r = recipe(s.recipeId); const item = r.ingredients[s.index];
    if (s.stack.length) return manualFoodView(s);
    const cur = item.food
      ? labeled('Matched', esc(item.food.name)) + `<div class="row">${previewText(NF.ingredientNutrition(item, item.food))}</div>` + btn('Remove Match', 'linkFood', { id: '' }, 'row red left')
      : '<div class="row muted small">Not matched yet. Choose the food that best describes this ingredient, including whether it is raw or cooked.</div>';
    const res = item.food ? NF.ingredientNutrition(item, item.food) : null;
    const weight = res && (res.pending === 'needsPieceWeight' || res.pending === 'needsSliceWeight')
      ? section('', numRow(res.pending === 'needsSliceWeight' ? 'Weight of One Slice' : 'Weight of One Piece', 'g', 'weight', s.d.weight) + btn('Save Weight', 'saveWeight', {}, 'row accent left'), 'Or edit the recipe and write this ingredient in grams.') : '';
    return `${sheetNav('Match Ingredient', '', btn('Done', 'closeSheet', {}, 'link b'))}
      <div class="search"><input type="search" data-b="query" value="${esc(s.d.query)}" placeholder="Search foods" data-live="linkResults"></div>
      <div class="content">${section('', `<div class="row t b">${esc(NF.lineText(item))}</div>${cur}`)}${weight}<div data-live="linkResults">${linkResults()}</div>
      ${section('', btn('Enter Values Manually', 'pushManual', {}, 'row'), 'Use the values on the package label if the food is not listed.')}</div>`;
  }
  function previewText(res) {
    return res.pending ? `<small class="orange">${icon('warn')} ${esc(NF.pendingMessage(res.pending))}</small>` : `<small class="accentText">${res.est ? '≈' : '='} ${NF.kcal(res.n.kcal)} for this ingredient</small>`;
  }
  function foodRow(f, action, data, line) {
    const meta = `${f.state && f.state !== 'unspecified' ? NF.STATES[f.state] + ' · ' : ''}${NF.kcal(f.per100.kcal)} ${f.basis === 'per100ml' ? 'per 100 ml' : 'per 100 g'}`;
    return row(`<span class="col"><span>${esc(f.name)}</span><small class="muted">${esc(meta)}</small>${line ? previewText(NF.ingredientNutrition(line, f)) : ''}</span>`, action, data);
  }
  function linkResults() {
    const s = topSheet(); if (!s || s.type !== 'link') return '';
    const r = recipe(s.recipeId); const item = r.ingredients[s.index];
    const results = NF.searchCatalog(CATALOG, s.d.query);
    return section('Local Catalog', (results.length ? '' : '<div class="row muted">No matches in the local catalog.</div>') + results.map((f) => foodRow(f, 'linkFood', { id: f.id }, item)).join(''), 'Values from USDA FoodData Central, per 100 g. Works offline.')
      + section('Open Food Facts', btn('Search Open Food Facts', 'offPreview', {}, 'row accent left') + (s.d.offMsg ? `<div class="row muted small">${esc(s.d.offMsg)}</div>` : ''), 'Packaged products, community data. Needs an internet connection.');
  }
  function manualFoodView(s) {
    const d = s.type === 'add' ? s.manual.d : s.stack[s.stack.length - 1].d;
    return `${sheetNav('Manual Values', btn(`${icon('back')}Back`, 'popSheet', {}, 'navback'), btn('Use', 'useManual', {}, 'link b'))}<div class="content">
      ${section('', `<div class="row">${field('m.name', d.name, 'Name')}</div><div class="row">${seg('m.basis', d.basis, [['per100g', 'per 100 g'], ['per100ml', 'per 100 ml']])}</div>`)}
      ${section(d.basis === 'per100g' ? 'Per 100 g' : 'Per 100 ml', numRow('Calories', 'kcal', 'm.kcal', d.kcal) + numRow('Protein', 'g', 'm.p', d.p) + numRow('Carbohydrates', 'g', 'm.c', d.c) + numRow('Fat', 'g', 'm.f', d.f))}
      ${section('', numRow('Weight of One Piece', 'g', 'm.piece', d.piece), 'Optional. Needed only if the recipe counts pieces (for example “2 bars”).')}</div>`;
  }
  function addSheet(s) {
    if (s.stack.length) return amountView(s, s.stack[s.stack.length - 1]);
    if (s.stack.length === 0 && s.manual) return manualFoodView(s);
    const kinds = seg('kind', s.d.kind, [['recipes', 'Recipes'], ['custom', 'Custom']]);
    let body = '';
    if (s.d.kind === 'custom') {
      const d = s.d;
      body = section('', `<div class="row">${field('cname', d.cname, 'Name, for example “Restaurant lunch”')}</div>`)
        + section('Nutrition', numRow('Calories', 'kcal', 'ckcal', d.ckcal) + numRow('Protein', 'g', 'cp', d.cp) + numRow('Carbohydrates', 'g', 'cc', d.cc) + numRow('Fat', 'g', 'cf', d.cf))
        + section('', btn(`Add to ${mealName(s.meal)}`, 'addCustom', {}, 'row accent center'));
    } else body = `<div data-live="addResults">${addResults()}</div>`;
    return `${sheetNav(`Add to ${mealName(s.meal)}`, btn('Cancel', 'closeSheet', {}, 'link'), '')}
      <div class="sheetbar">${kinds}${s.d.kind !== 'custom' ? `<div class="search"><input type="search" data-b="query" value="${esc(s.d.query)}" placeholder="Search recipes" data-live="addResults"></div>` : ''}</div>
      <div class="content">${body}</div>`;
  }
  function addResults() {
    const s = topSheet(); if (!s || s.type !== 'add') return '';
    {
      const list = NF.filterRecipes(state.recipes, { search: s.d.query, scope: 'all' });
      if (!state.recipes.length) return section('', '<div class="row muted">The recipe library is empty.</div>');
      return section('', list.map((r) => {
        const n = NF.recipeNutrition(r);
        return n ? row(`<span class="col"><span>${esc(r.title)}</span><small class="muted">${NF.kcal(n.perServing.kcal)} per serving</small></span>`, 'pickRecipe', { id: r.id })
          : `<div class="row disabled"><span class="col"><span>${esc(r.title)}</span><small class="muted">No nutrition data — add it in Recipes first</small></span></div>`;
      }).join(''));
    }
    return '';
  }
  function amountView(s, a) {
    const d = a.d; const units = NF.diaryUnits(a.target.source);
    const quick = d.unit === 'g' || d.unit === 'ml' ? [50, 100, 150, 200] : d.unit === 'serving' ? [0.5, 1, 1.5, 2] : [1, 2, 3];
    const isEdit = s.type === 'editEntry';
    const left = isEdit || s.direct ? btn('Cancel', 'closeSheet', {}, 'link') : btn(`${icon('back')}Back`, 'popSheet', {}, 'navback');
    return `${sheetNav(isEdit ? 'Edit Entry' : 'Add to Diary', left, btn(isEdit ? 'Save' : 'Add', 'saveEntry', {}, 'link b'))}<div class="content">
      ${section('', `<div class="row t b">${esc(a.target.name)}</div>`)}
      ${section('Amount', (units.length > 1 ? `<div class="row">${seg('a.unit', d.unit, units.map((u) => [u, NF.unitName(u)]), true)}</div>` : '')
        + numRow('Quantity', NF.unitName(d.unit, Number(d.qty) || 2), 'a.qty', d.qty, 'amountPreview')
        + `<div class="row chips">${quick.map((v) => btn(NF.numberText(v), 'quick', { v }, `chip ${String(v) === d.qty ? 'on' : ''}`)).join('')}</div>`)}
      ${section('Nutrition', `<div data-live="amountPreview">${amountPreview()}</div>`)}
      ${section('', `<label class="row lab"><span>Meal</span>${select('a.meal', d.meal, NF.MEALS.map((m) => [m.id, m.name]))}</label>`)}
      ${isEdit ? section('', btn('Delete Entry', 'deleteEntry', {}, 'row red center')) : ''}</div>`;
  }
  function currentAmount() {
    const s = topSheet(); if (!s) return null;
    if (s.type === 'editEntry') return s.a;
    if (s.type === 'add' && s.stack.length) return s.stack[s.stack.length - 1];
    return null;
  }
  function amountPreview() {
    const a = currentAmount(); if (!a) return '';
    try {
      const q = NF.decimal(a.d.qty, 'Quantity');
      const r = NF.logCalc(a.target.source, q, a.d.unit);
      return labeled('Calories', NF.kcal(r.n.kcal)) + labeled('Protein', NF.grams(r.n.p)) + labeled('Carbohydrates', NF.grams(r.n.c)) + labeled('Fat', NF.grams(r.n.f))
        + (r.status !== 'complete' ? `<div class="row small ${r.status === 'partial' ? 'orange' : 'muted'}">${NF.STATUS[r.status].text}</div>` : '');
    } catch (e) { return '<div class="row muted">Enter an amount greater than 0.</div>'; }
  }
  function goalsSheet(s) {
    const d = s.d;
    return `${sheetNav('Goals & Preferences', btn('Cancel', 'closeSheet', {}, 'link'), btn('Save', 'saveGoals', {}, 'link b'))}<div class="content">
      ${section('Goal', `<div class="row">${seg('goal', d.goal, [['muscleGain', 'Muscle Gain'], ['maintenance', 'Maintenance'], ['weightLoss', 'Weight Loss']])}</div>`)}
      ${section('Daily Targets', numRow('Calories', 'kcal', 'kcal', d.kcal) + numRow('Protein', 'g', 'p', d.p) + numRow('Carbohydrates', 'g', 'c', d.c) + numRow('Fat', 'g', 'f', d.f), 'Enter your own reference values. NutriFit does not estimate needs from body data and does not recommend restrictive targets.')}
      ${section("Foods I Don't Like", d.list.map((x, i) => `<div class="row"><span class="grow">${esc(x)}</span>${btn('Remove', 'removeDisliked', { i }, 'link red')}</div>`).join('')
        + `<div class="row">${field('newDisliked', d.newDisliked, 'Add a food, for example lentejas')}${btn('Add', 'addDisliked', {}, 'link b')}</div>`,
        'One food per row. Recipes that contain any of them are hidden in the library (you can show them) and never suggested.')}
      ${section('Food Preferences', `<div class="row">${field('prefs', d.prefs, 'For example: vegetarian, high protein')}</div>`, 'A note for yourself. It does not filter recipes.')}</div>`;
  }
  function importSheet(s) {
    if (s.step === 'creators') return creatorsView(s);
    const d = s.d;
    return `${sheetNav('Import Recipe', btn('Cancel', 'closeSheet', {}, 'link'), '')}<div class="content">
      <p class="banner">Proposal for Phase 7 — first mechanism: pasted text.</p>
      ${section('Paste Recipe Text', `<div class="row"><textarea class="ta" rows="7" data-b="text" placeholder="Title&#10;4 servings · 30 min&#10;200 g chickpeas&#10;1 onion&#10;Cook everything…">${esc(d.text)}</textarea></div>${btn('Review Recipe', 'parseImport', {}, 'row accent center')}`, 'Works for any source: copy the caption of an Instagram or TikTok post, a YouTube description or a Cookidoo recipe.')}
      ${section('Coming Later', '<div class="row muted small">Recipe websites, files (TXT, PDF, DOCX) and saved creators will be added one by one after pasted text works well.</div>')}
</div>`;
  }
  function creatorsView(s) {
    const d = s.d;
    return `${sheetNav('Creators', btn(`${icon('back')}Back`, 'importHome', {}, 'navback'), '')}<div class="content">
      ${section('', state.creators.length ? state.creators.map((c, i) => `<div class="row"><a class="grow" href="${esc(c.url)}" target="_blank" rel="noopener">${esc(c.name)}<small class="muted block">${esc(c.url)}</small></a>${btn('Delete', 'delCreator', { i }, 'link red')}</div>`).join('') : '<div class="row muted">No saved creators.</div>',
        'Open a profile, find a recipe and import it with its link or by pasting its text. No automatic following or notifications.')}
      ${section('Add Creator', `<div class="row">${field('cname', d.cname, 'Name')}</div><div class="row">${field('curl', d.curl, 'Profile link')}</div>${btn('Save Creator', 'addCreator', {}, 'row accent left')}`)}</div>`;
  }
  function conflictSheet() {
    return `${sheetNav('Resolve Conflict', btn('Later', 'closeSheet', {}, 'link'), '')}<div class="content">
      <p class="banner">Proposal for Phase 9 — example only.</p>
      ${section('', '<div class="row">Both of you changed “Servings” of Lentejas con chorizo while offline. Other changes were merged automatically.</div>')}
      ${section('On This iPhone', labeled('Servings', '4') + btn('Keep This Version', 'resolveConflict', {}, 'row accent left'))}
      ${section("On Dad's iPhone", labeled('Servings', '6') + btn('Keep This Version', 'resolveConflict', {}, 'row accent left'))}</div>`;
  }
  const SHEETS = { profile: profileEditorSheet, editor: editorSheet, filters: filtersSheet, duplicates: duplicateSheet, link: linkSheet, add: addSheet, editEntry: (s) => amountView(s, s.a), goals: goalsSheet, import: importSheet, conflict: conflictSheet };

  // ---------- Recipe form ----------
  function formNutrition(d) {
    const texts = [d.kcal, d.p, d.c, d.f];
    if (d.orig && JSON.stringify(d.orig.texts) === JSON.stringify(texts)) return { values: d.orig.values, basis: d.basis };
    const vals = [NF.decimal(d.kcal, 'Calories'), NF.decimal(d.p, 'Protein'), NF.decimal(d.c, 'Carbohydrates'), NF.decimal(d.f, 'Fat')];
    if (vals.every((v) => v === null)) return null;
    if (vals.some((v) => v === null)) throw new Error('Nutrition: Enter calories, protein, carbohydrates and fat, or leave all four empty.');
    return { values: { kcal: vals[0], p: vals[1], c: vals[2], f: vals[3] }, basis: d.basis };
  }
  function formFromRecipe(r) {
    const d = {
      title: r ? r.title : '', summary: r ? r.summary : '', meals: r ? [...r.meals] : [], prepMethod: r && r.prepMethod ? r.prepMethod : '',
      servings: r ? r.servings : 1, prep: r && r.prepMinutes != null ? String(r.prepMinutes) : '', ingredients: r ? NF.formatList(r.ingredients) : '',
      instructions: r ? r.instructions : '', basis: r && r.nutrition ? r.nutrition.basis : 'perServing', kcal: '', p: '', c: '', f: '',
      source: r ? r.source : '', notes: r ? r.notes : '', favorite: r ? r.favorite : false, image: r ? r.image : null, orig: null,
    };
    if (r && r.nutrition) {
      const v = r.nutrition.values;
      [d.kcal, d.p, d.c, d.f] = [v.kcal, v.p, v.c, v.f].map(NF.numberText);
      d.orig = { texts: [d.kcal, d.p, d.c, d.f], values: v };
    }
    return d;
  }
  function draftFromForm(d) {
    const title = d.title.trim();
    if (!title) throw new Error('Title: This field is required.');
    if (title.length > 150) throw new Error('Title: Use at most 150 characters.');
    const prep = NF.integer(d.prep, 'Preparation time');
    if (prep !== null && prep > 1440) throw new Error('Preparation time: Use a number of minutes from 0 to 1440.');
    return {
      title, summary: d.summary.trim(), meals: [...d.meals], prepMethod: d.prepMethod || null, servings: d.servings, prepMinutes: prep,
      ingredients: NF.parseList(d.ingredients), instructions: d.instructions.trim(), nutrition: formNutrition(d),
      source: d.source.trim(), notes: d.notes.trim(), favorite: d.favorite, image: d.image,
    };
  }

  // ---------- Overlays ----------
  function dialogView() {
    const g = ui.dialog; if (!g) return '';
    return `<div class="scrim" data-a="closeDialog"></div><div class="actionsheet"><div class="asgroup">${g.title ? `<div class="astitle"><b>${esc(g.title)}</b>${g.message ? `<span>${esc(g.message)}</span>` : ''}</div>` : ''}
      ${g.actions.map((a, i) => `<button class="${a.role === 'destructive' ? 'red' : ''}" data-a="dialogAction" data-i="${i}">${esc(a.label)}</button>`).join('')}</div>
      <button class="ascancel" data-a="closeDialog">Cancel</button></div>`;
  }
  function alertView() {
    if (!ui.error) return '';
    const [head, ...rest] = ui.error.split(': ');
    return `<div class="scrim"></div><div class="alert"><b>${esc(rest.length ? head : 'Error')}</b><span>${esc(rest.length ? rest.join(': ') : head)}</span><button data-a="closeError">OK</button></div>`;
  }

  // ---------- Phone ----------
  function tabBar() {
    const tabs = [['home', 'Home'], ['recipes', 'Recipes'], ['diary', 'Diary'], ['profile', 'Profile']];
    return `<nav class="tabbar">${tabs.map(([id, name]) => `<button class="${ui.tab === id ? 'on' : ''}" data-a="tab" data-v="${id}">${icon(id)}<span>${name}</span></button>`).join('')}</nav>`;
  }
  function currentScreen() {
    const stack = ui.stacks[ui.tab]; const top = stack[stack.length - 1];
    if (top && top.type === 'recipe') return recipeDetail(top.id);
    return { home: homeScreen, recipes: recipesScreen, diary: diaryScreen, profile: profileScreen }[ui.tab]();
  }
  function topSheet() { return ui.sheets[ui.sheets.length - 1] || null; }
  function phoneHTML() {
    const status = `<div class="status"><span>9:41</span><span class="island"></span><span class="sicons">●●● ▮</span></div>`;
    if (!state.profiles.length || !profile()) return `${status}<div class="app">${setupScreen()}</div>${alertView()}`;
    const sheets = ui.sheets.map((s, i) => `<div class="scrim" style="z-index:${20 + i * 2}"></div><div class="sheet" style="z-index:${21 + i * 2};top:${44 + i * 10}px">${SHEETS[s.type](s)}</div>`).join('');
    return `${status}<div class="app">${currentScreen()}${tabBar()}</div>${sheets}${dialogView()}${alertView()}`;
  }

  // ---------- Live regions ----------
  const LIVE = { recipeList, editorFoot, linkResults, addResults, amountPreview };
  function refreshLive(names) {
    names.forEach((n) => document.querySelectorAll(`#phone div[data-live="${n}"], #phone span[data-live="${n}"]`).forEach((el) => { el.innerHTML = LIVE[n](); }));
  }

  // ---------- Binding ----------
  function bindTarget(path, ctx) {
    const parts = path.split('.');
    if (ctx === 'root') {
      if (parts[0] === 'recipes') return [ui.root.recipes, parts[1]];
      if (parts[0] === 'diary') return [ui.root.diary, parts[1]];
    }
    if (parts[0] === 'setup') return [ui.root.setup, parts[1]];
    if (parts[0] === 'profile') return [profile(), parts[1]];
    if (parts[0] === 'notif') { let o = profile().notif; parts.slice(1, -1).forEach((p) => { o = o[p]; }); return [o, parts[parts.length - 1]]; }
    const s = topSheet();
    if (parts[0] === 'a') return [currentAmount().d, parts[1]];
    if (parts[0] === 'm') return [s.stack.length ? s.stack[s.stack.length - 1].d : s.manual.d, parts[1]];
    if (parts[0] === 'diary' || parts[0] === 'recipes') return [ui.root[parts[0]], parts[1]];
    return [s.d, parts[0]];
  }
  function setBound(el) {
    const [obj, k] = bindTarget(el.dataset.b, el.dataset.ctx);
    if (!obj) return;
    if (el.type === 'checkbox') obj[k] = el.checked;
    else if (el.dataset.b === 'diary.dayISO') { const [y, m, d] = el.value.split('-').map(Number); if (y) ui.root.diary.day = y * 10000 + m * 100 + d; }
    else if (el.dataset.b === 'profile.waterGoal' || el.dataset.b === 'notif.every') obj[k] = Number(el.value) || obj[k];
    else obj[k] = el.value;
  }

  // ---------- Actions ----------
  const fail = (e) => { ui.error = e.message || String(e); };
  const A = {
    tab: (ds) => { if (ui.tab === ds.v) ui.stacks[ds.v] = []; ui.tab = ds.v; },
    back: () => { ui.stacks[ui.tab].pop(); },
    closeSheet: () => { ui.sheets.pop(); },
    popSheet: () => { const s = topSheet(); if (s.stack.length) s.stack.pop(); else s.manual = null; },
    closeDialog: () => { ui.dialog = null; },
    closeError: () => { ui.error = null; },
    dialogAction: (ds) => { const a = ui.dialog.actions[Number(ds.i)]; ui.dialog = null; a.act(); },
    segment: (ds) => { const el = { dataset: { b: ds.b }, value: ds.v, type: 'seg' }; setBound(el); },

    createFirstProfile: () => {
      try {
        const name = validName(ui.root.setup.name, []);
        const p = newProfile(name); state.profiles.push(p); state.activeId = p.id; ui.root.setup.name = '';
      } catch (e) { fail(e); }
    },
    switchProfile: (ds) => { state.activeId = ds.id; Object.keys(ui.stacks).forEach((k) => { ui.stacks[k] = []; }); ui.root.diary.day = today(); },
    addProfile: () => { ui.sheets.push({ type: 'profile', mode: 'create', d: { name: '' } }); },
    renameProfile: (ds) => { const p = state.profiles.find((q) => q.id === ds.id); ui.sheets.push({ type: 'profile', mode: 'rename', id: p.id, d: { name: p.name } }); },
    saveProfile: () => {
      const s = topSheet();
      try {
        const others = state.profiles.filter((p) => p.id !== s.id).map((p) => p.name);
        const name = validName(s.d.name, others);
        if (s.mode === 'create') {
          if (state.profiles.length >= 2) throw new Error('NutriFit supports up to 2 profiles.');
          state.profiles.push(newProfile(name));
        } else state.profiles.find((p) => p.id === s.id).name = name;
        ui.sheets.pop();
      } catch (e) { fail(e); }
    },
    profileMenu: (ds) => {
      const p = state.profiles.find((q) => q.id === ds.id);
      ui.dialog = { title: p.name, actions: [
        { label: 'Rename', act: () => A.renameProfile({ id: p.id }) },
        { label: `Delete ${p.name}`, role: 'destructive', act: () => { ui.dialog = { title: 'Delete Profile?', message: `This permanently deletes ${p.name}'s diary and water records on this iPhone. Shared recipes are not affected.`, actions: [{ label: `Delete ${p.name}`, role: 'destructive', act: () => deleteProfile(p.id) }] }; } },
      ] };
    },

    scope: (ds) => { ui.root.recipes.scope = ds.v; },
    openFilters: () => {
      const f = ui.root.recipes.filters;
      ui.sheets.push({ type: 'filters', d: { prepMethod: f.prepMethod || '', maxPrep: NF.numberText(f.maxPrep), maxKcal: NF.numberText(f.maxKcal), minProtein: NF.numberText(f.minProtein), maxCarbs: NF.numberText(f.maxCarbs), maxFat: NF.numberText(f.maxFat) } });
    },
    clearFilterFields: () => { const d = topSheet().d; Object.keys(d).forEach((k) => { d[k] = ''; }); },
    applyFilters: () => {
      const d = topSheet().d;
      try {
        const f = {
          prepMethod: d.prepMethod || null, maxPrep: NF.integer(d.maxPrep, 'Max preparation time'), maxKcal: NF.decimal(d.maxKcal, 'Max calories'),
          minProtein: NF.decimal(d.minProtein, 'Min protein'), maxCarbs: NF.decimal(d.maxCarbs, 'Max carbohydrates'), maxFat: NF.decimal(d.maxFat, 'Max fat'),
        };
        Object.keys(f).forEach((k) => { if (f[k] === null) delete f[k]; });
        ui.root.recipes.filters = f; ui.sheets.pop();
      } catch (e) { fail(e); }
    },
    clearFilters: () => { ui.root.recipes.filters = {}; },
    openRecipe: (ds) => { ui.stacks[ui.tab].push({ type: 'recipe', id: ds.id }); },
    openEditor: (ds) => { const r = ds.id ? recipe(ds.id) : null; ui.sheets.push({ type: 'editor', mode: r ? 'edit' : 'create', id: r ? r.id : null, d: formFromRecipe(r) }); },
    servings: (ds) => { const d = topSheet().d; d.servings = Math.min(100, Math.max(1, d.servings + Number(ds.n))); },
    removePhoto: () => { topSheet().d.image = null; },
    saveRecipe: () => {
      const s = topSheet();
      try {
        const draft = draftFromForm(s.d);
        const old = s.id ? recipe(s.id) : null;
        if (!old || NF.key(old.title) !== NF.key(draft.title)) {
          const matches = state.recipes.filter((r) => r.id !== s.id && NF.isDuplicate(draft, r)).map((r) => r.id);
          if (matches.length) { ui.sheets.push({ type: 'duplicates', draft, matches, editorIndex: ui.sheets.length - 1 }); return; }
        }
        commitRecipe(s, draft);
      } catch (e) { fail(e); }
    },
    saveAnyway: () => { const dup = ui.sheets.pop(); commitRecipe(topSheet(), dup.draft); },
    toggleFav: (ds) => { const r = recipe(ds.id); r.favorite = !r.favorite; },
    recipeMenu: (ds) => {
      const r = recipe(ds.id);
      ui.dialog = { title: r.title, actions: [
        { label: 'Edit', act: () => A.openEditor({ id: r.id }) },
        { label: 'Delete', role: 'destructive', act: () => { ui.dialog = { title: 'Delete Recipe?', message: `“${r.title}” will be deleted from the recipe library.`, actions: [{ label: 'Delete', role: 'destructive', act: () => { state.recipes = state.recipes.filter((x) => x.id !== r.id); ui.stacks[ui.tab].pop(); } }] }; } },
      ] };
    },
    useCalc: (ds) => {
      const r = recipe(ds.id);
      const apply = () => { const c = recipeCalc(r); r.nutrition = { values: c.total, basis: 'wholeRecipe' }; r.nutritionSource = 'calculated'; r.calcStatus = c.status; };
      if (r.nutrition && r.nutritionSource === 'manual') {
        ui.dialog = { title: 'Replace Nutrition?', message: 'The values you entered will be replaced by the calculation from the ingredients.', actions: [{ label: 'Use Calculated Values', act: apply }, { label: 'Keep Current Values', act: () => {} }] };
      } else apply();
    },
    openLink: (ds) => { const r = recipe(ds.id); ui.sheets.push({ type: 'link', recipeId: r.id, index: Number(ds.i), d: { query: r.ingredients[Number(ds.i)].name, weight: '', offMsg: '' }, stack: [] }); },
    linkFood: (ds) => { const s = topSheet(); recipe(s.recipeId).ingredients[s.index].food = ds.id ? food(ds.id) : null; ui.sheets.pop(); },
    saveWeight: () => {
      const s = topSheet(); const item = recipe(s.recipeId).ingredients[s.index];
      try {
        const g = NF.decimal(s.d.weight, 'Weight');
        if (!g || g <= 0) throw new Error('Weight: Enter a weight greater than 0 g.');
        const res = NF.ingredientNutrition(item, item.food);
        item.food = { ...item.food, ...(res.pending === 'needsSliceWeight' ? { sliceGrams: g } : { pieceGrams: g, pieceLabel: '1 piece (entered manually)' }) };
      } catch (e) { fail(e); }
    },
    offPreview: () => { topSheet().d.offMsg = 'The web preview cannot reach Open Food Facts. In the app this searches packaged products online; here use the local catalog or manual values.'; },
    pushManual: () => { const s = topSheet(); s.stack.push({ d: { name: s.d.query, basis: 'per100g', kcal: '', p: '', c: '', f: '', piece: '' } }); },
    pushManualAdd: () => { const s = topSheet(); s.manual = { d: { name: s.d.query, basis: 'per100g', kcal: '', p: '', c: '', f: '', piece: '' } }; },
    useManual: () => {
      const s = topSheet(); const d = s.stack.length ? s.stack[s.stack.length - 1].d : s.manual.d;
      try {
        const v = [NF.decimal(d.kcal, 'Calories'), NF.decimal(d.p, 'Protein'), NF.decimal(d.c, 'Carbohydrates'), NF.decimal(d.f, 'Fat')];
        if (v.some((x) => x === null)) throw new Error('Nutrition: Enter calories, protein, carbohydrates and fat.');
        if (!d.name.trim()) throw new Error('Name: This field is required.');
        const piece = NF.decimal(d.piece, 'Weight of one piece');
        const f = { id: `manual:${uid()}`, name: d.name.trim(), aliases: [], state: 'unspecified', basis: d.basis, per100: { kcal: v[0], p: v[1], c: v[2], f: v[3] }, density: null, pieceGrams: piece, pieceLabel: piece ? '1 piece (entered manually)' : null, sliceGrams: null, reference: 'Entered manually' };
        if (s.type === 'link') { recipe(s.recipeId).ingredients[s.index].food = f; ui.sheets.pop(); } else { s.manual = null; pushAmount(s, { name: f.name, source: { type: 'food', food: f } }); }
      } catch (e) { fail(e); }
    },

    openAdd: (ds) => { ui.sheets.push({ type: 'add', meal: ds.meal, day: ds.day ? Number(ds.day) : (ui.tab === 'diary' ? ui.root.diary.day : today()), d: { kind: 'recipes', query: '', offMsg: '', cname: '', ckcal: '', cp: '', cc: '', cf: '' }, stack: [], manual: null }); },
    pickFood: (ds) => { const f = food(ds.id); pushAmount(topSheet(), { name: f.name, source: { type: 'food', food: f } }); },
    pickRecipe: (ds) => { const r = recipe(ds.id); pushAmount(topSheet(), { name: r.title, source: recipeSource(r) }); },
    toggleTag: (ds) => { const d = topSheet().d; d.meals = d.meals.includes(ds.v) ? d.meals.filter((m) => m !== ds.v) : [...d.meals, ds.v]; },
    toggleDisliked: () => { ui.root.recipes.showDisliked = !ui.root.recipes.showDisliked; },
    selectBar: (ds) => { const d = ui.root.diary; d.selected = d.selected === Number(ds.day) ? null : Number(ds.day); },
    clearBar: () => { ui.root.diary.selected = null; },
    openDay: (ds) => { ui.root.diary.day = Number(ds.day); ui.root.diary.view = 'day'; ui.root.diary.selected = null; },
    addDisliked: () => { const d = topSheet().d; NF.prefItems(d.newDisliked).forEach((x) => { if (!d.list.some((y) => NF.key(y) === NF.key(x))) d.list.push(x); }); d.newDisliked = ''; },
    removeDisliked: (ds) => { topSheet().d.list.splice(Number(ds.i), 1); },
    removeWater: (ds) => { state.water = state.water.filter((w) => w.id !== ds.id); },
    deleteMyProfile: () => { const p = profile(); ui.dialog = { title: 'Delete Profile?', message: `This permanently deletes ${p.name}'s diary and water records on this iPhone. Shared recipes are not affected.`, actions: [{ label: `Delete ${p.name}`, role: 'destructive', act: () => deleteProfile(p.id) }] }; },
    logSuggestion: (ds) => {
      const r = recipe(ds.id);
      const sh = { type: 'add', meal: ds.meal, day: today(), d: { kind: 'recipes', query: '' }, stack: [], manual: null, direct: true };
      ui.sheets.push(sh); pushAmount(sh, { name: r.title, source: recipeSource(r) });
      sh.stack[0].d.qty = NF.numberText(Number(ds.servings));
    },
    addRecipeToDiary: (ds) => { const r = recipe(ds.id); const now = NF.suggestedMeal(); const s = { type: 'add', meal: !r.meals.length || r.meals.includes(now) ? now : NF.MEALS.map((m) => m.id).find((m) => r.meals.includes(m)), day: today(), d: { kind: 'recipes', query: '' }, stack: [], manual: null, direct: true }; ui.sheets.push(s); pushAmount(s, { name: r.title, source: recipeSource(r) }); },
    quick: (ds) => { currentAmount().d.qty = NF.numberText(Number(ds.v)); },
    saveEntry: () => {
      const s = topSheet(); const a = currentAmount();
      try {
        const q = NF.decimal(a.d.qty, 'Quantity');
        if (q === null) throw new Error('Quantity: Enter an amount.');
        const r = NF.logCalc(a.target.source, q, a.d.unit);
        if (s.type === 'editEntry') {
          Object.assign(state.diary.find((e) => e.id === s.entryId), { quantity: q, unit: a.d.unit, meal: a.d.meal, n: r.n, status: r.status });
        } else {
          state.diary.push({ id: uid(), profileId: state.activeId, day: s.day, meal: a.d.meal, name: a.target.name, quantity: q, unit: a.d.unit, source: a.target.source, n: r.n, status: r.status, createdAt: Date.now() });
        }
        ui.sheets.pop();
      } catch (e) { fail(e); }
    },
    addCustom: () => {
      const s = topSheet(); const d = s.d;
      try {
        if (!d.cname.trim()) throw new Error('Name: This field is required.');
        const v = [NF.decimal(d.ckcal, 'Calories'), NF.decimal(d.cp, 'Protein'), NF.decimal(d.cc, 'Carbohydrates'), NF.decimal(d.cf, 'Fat')];
        if (v.some((x) => x === null)) throw new Error('Nutrition: Enter calories, protein, carbohydrates and fat.');
        const source = { type: 'custom', perServing: { kcal: v[0], p: v[1], c: v[2], f: v[3] } };
        const r = NF.logCalc(source, 1, 'serving');
        state.diary.push({ id: uid(), profileId: state.activeId, day: s.day, meal: s.meal, name: d.cname.trim(), quantity: 1, unit: 'serving', source, n: r.n, status: r.status, createdAt: Date.now() });
        ui.sheets.pop();
      } catch (e) { fail(e); }
    },
    editEntry: (ds) => {
      const e = state.diary.find((x) => x.id === ds.id);
      ui.sheets.push({ type: 'editEntry', entryId: e.id, a: { target: { name: e.name, source: e.source }, d: { qty: NF.numberText(e.quantity), unit: e.unit, meal: e.meal } } });
    },
    deleteEntry: () => {
      const s = topSheet(); const e = state.diary.find((x) => x.id === s.entryId);
      ui.dialog = { title: 'Delete Entry?', message: `“${e.name}” will be removed from this day.`, actions: [{ label: 'Delete', role: 'destructive', act: () => { state.diary = state.diary.filter((x) => x.id !== e.id); ui.sheets.pop(); } }] };
    },
    day: (ds) => { ui.root.diary.day = NF.addDays(ui.root.diary.day, Number(ds.n)); },
    today: () => { ui.root.diary.day = today(); },

    openGoals: () => { const p = profile(); const t = p.targets; ui.sheets.push({ type: 'goals', d: { goal: p.goal, kcal: NF.numberText(t.kcal), p: NF.numberText(t.p), c: NF.numberText(t.c), f: NF.numberText(t.f), prefs: p.prefs, list: NF.prefItems(p.dislikes), newDisliked: '' } }); },
    saveGoals: () => {
      const d = topSheet().d; const p = profile();
      try {
        p.targets = { kcal: NF.decimal(d.kcal, 'Calories'), p: NF.decimal(d.p, 'Protein'), c: NF.decimal(d.c, 'Carbohydrates'), f: NF.decimal(d.f, 'Fat') };
        p.goal = d.goal; p.prefs = d.prefs.trim(); p.dislikes = [...d.list, ...NF.prefItems(d.newDisliked)].join(', '); ui.sheets.pop();
      } catch (e) { fail(e); }
    },
    addWater: (ds) => { state.water.push({ id: uid(), profileId: state.activeId, day: today(), ml: Number(ds.ml), at: Date.now() }); },
    openImport: () => { ui.sheets.push({ type: 'import', step: 'home', d: { text: '', url: '', linkMsg: '', cname: '', curl: '' } }); },
    importHome: () => { topSheet().step = 'home'; },
    creators: () => { topSheet().step = 'creators'; },
    addCreator: () => {
      const d = topSheet().d;
      if (!d.cname.trim() || !/^https?:\/\//i.test(d.curl.trim())) { ui.error = 'Creator: Enter a name and a link starting with https://'; return; }
      state.creators.push({ name: d.cname.trim(), url: d.curl.trim() }); d.cname = ''; d.curl = '';
    },
    delCreator: (ds) => { state.creators.splice(Number(ds.i), 1); },
    readLink: () => {
      const d = topSheet().d; const u = d.url.toLowerCase();
      d.linkMsg = /instagram|tiktok/.test(u) ? 'Instagram and TikTok usually block automatic reading. Open the post, copy the caption and paste it above.'
        : /youtube|youtu\.be/.test(u) ? 'The app reads the public video description when available. Otherwise, paste it above.'
          : /cookidoo/.test(u) ? 'Cookidoo requires signing in, so the app cannot read it. Copy the recipe text and paste it above.'
            : 'In the app, recipe websites with structured recipe data are read automatically. The web preview cannot open other websites.';
    },
    parseImport: () => {
      const s = topSheet();
      if (!s.d.text.trim()) { ui.error = 'Text: Paste the recipe text first.'; return; }
      openImported(parseRecipeText(s.d.text));
    },
    chooseFolder: () => { state.shared = { lastSync: Date.now(), pending: 0 }; },
    syncNow: () => { state.shared.lastSync = Date.now(); state.shared.pending = 0; },
    showConflict: () => { ui.sheets.push({ type: 'conflict' }); },
    resolveConflict: () => { ui.sheets.pop(); },
    backupNow: () => { state.backup = Date.now(); },
    restoreBackup: () => { ui.dialog = { title: 'Restore Backup?', message: 'Your private data on this iPhone will be replaced by the backup. Shared recipes are not affected.', actions: [{ label: 'Restore', role: 'destructive', act: () => {} }] }; },
  };
  function validName(raw, others) {
    const name = String(raw || '').trim();
    if (!name) throw new Error('Name: This field is required.');
    if (name.length > 30) throw new Error('Name: Use at most 30 characters.');
    if (others.some((o) => NF.key(o) === NF.key(name))) throw new Error('Name: Another profile already uses this name.');
    return name;
  }
  function deleteProfile(id) {
    state.diary = state.diary.filter((e) => e.profileId !== id);
    state.water = state.water.filter((w) => w.profileId !== id);
    state.profiles = state.profiles.filter((p) => p.id !== id);
    if (state.activeId === id) state.activeId = state.profiles[0] ? state.profiles[0].id : null;
    Object.keys(ui.stacks).forEach((k) => { ui.stacks[k] = []; });
  }
  function commitRecipe(s, draft) {
    if (s.mode === 'create') {
      state.recipes.push({ id: uid(), ...draft, ingredients: draft.ingredients.map((l) => ({ ...l, food: null })), nutritionSource: 'manual', calcStatus: null, createdAt: Date.now() });
    } else {
      const r = recipe(s.id);
      const links = {}; r.ingredients.forEach((i) => { if (i.food) links[NF.key(i.name)] = i.food; });
      const changed = JSON.stringify(draft.nutrition) !== JSON.stringify(r.nutrition);
      Object.assign(r, draft, { ingredients: draft.ingredients.map((l) => ({ ...l, food: links[NF.key(l.name)] || null })) });
      if (changed) { r.nutritionSource = 'manual'; r.calcStatus = null; }
    }
    ui.sheets.pop();
  }
  function recipeSource(r) {
    return { type: 'recipe', recipeId: r.id, title: r.title, perServing: NF.recipeNutrition(r).perServing, status: r.nutritionSource === 'calculated' ? r.calcStatus : null };
  }
  function pushAmount(s, target) {
    const unit = NF.diaryUnits(target.source)[0];
    s.stack.push({ target, d: { qty: NF.numberText(NF.defaultQuantity(unit)), unit, meal: s.meal } });
  }
  function parseRecipeText(text) {
    const lines = text.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
    const title = (lines.shift() || 'Imported recipe').replace(/^#+\s*/, '');
    const ings = []; const steps = []; let servings = 1; let prep = '';
    lines.forEach((l) => {
      const sv = l.match(/(\d+)\s*(servings|raciones|personas|people)/i); if (sv) servings = Math.min(100, Number(sv[1]));
      const tm = l.match(/(\d+)\s*(min|minutos|minutes)/i); if (tm && !prep) prep = tm[1];
      if (sv || /^(ingredients|ingredientes|instructions|preparación|preparacion|steps)\s*:?$/i.test(l)) return;
      const p = NF.parseLine(l);
      if (p && p.quantity !== null && l.length < 70) ings.push(l.replace(/^[-•*·]\s*/, '')); else if (!tm || l.length > 25) steps.push(l);
    });
    return { title, servings, prep, ingredients: ings.join('\n'), instructions: steps.join('\n') };
  }
  function openImported(x) {
    ui.sheets.pop();
    const d = formFromRecipe(null);
    Object.assign(d, { title: x.title, servings: x.servings, prep: x.prep, ingredients: x.ingredients, instructions: x.instructions, source: 'Imported text' });
    ui.tab = 'recipes';
    ui.sheets.push({ type: 'editor', mode: 'create', id: null, d, imported: true });
  }

  // ---------- Side panel ----------
  const PHASES = [
    { n: 1, name: 'Fundamentos', built: true, items: ['Primera vez: crear tu perfil (uno por iPhone).', 'Cuatro pestañas; Home, Recipes y Diary muestran «pendiente».', 'Profile: renombrar y borrar (con confirmación).'], try: 'Botón «Ver primera vez» y crea tu perfil.' },
    { n: 2, name: 'Biblioteca de recetas', built: true, items: ['Lista con etiquetas de comida (una receta puede servir para varias: Breakfast, Lunch, Snack, Dinner), Favoritos, búsqueda y filtros por ración y por método (Thermomix, Air Fryer, Oven…).', 'Crear/editar con todos los campos, ingredientes uno por línea, foto.', 'Nutrición manual por ración o receta entera.', 'Aviso de duplicados con comparación.'], try: 'Crea una receta llamada «lentejas con chorizo» para ver el aviso de duplicado.' },
    { n: 3, name: 'Motor nutricional', built: true, items: ['Tocar un ingrediente para vincularlo a un alimento del catálogo USDA (145).', 'Cálculo Complete / Estimated / Partial.', '«Use Calculated Values» sin pisar valores manuales sin preguntar.', 'Valores manuales de etiqueta y peso de una unidad.'], try: 'Abre «Pollo con arroz» y pulsa «Use Calculated Values»; en «Lentejas» mira por qué es Partial (la sal).' },
    { n: 4, name: 'Diario', built: true, items: ['Diary: un día cada vez, 4 comidas, totales y resumen.', 'Añadir recetas en raciones (por defecto) o comidas personalizadas.', 'Editar cantidad recalcula; borrar con confirmación.', 'Home con el día de hoy; «Add to Diary» en recetas.'], try: 'En Diary, «Add to Dinner» → elige una receta → 1,5 raciones.' },
    { n: 5, name: 'Perfiles y objetivos', built: true, items: ['Objetivo (Muscle Gain / Maintenance / Weight Loss) y macros objetivo introducidos a mano.', 'Anillo y barras de progreso en Home y Diary.', 'Home propone la próxima comida según la hora, con botón rápido y recetas que encajan con lo que queda de tus objetivos.', 'Alimentos que no te gustan (lista, uno por fila): esas recetas se ocultan en la biblioteca (se pueden mostrar) y nunca se sugieren.'], try: 'Home → «Next: …». Juan no quiere champiñones: en Recipes el risotto está oculto (botón al final para mostrarlo).' },
    { n: 6, name: 'Historial y gráficos', built: true, items: ['Diary con Day / Week / Month.', 'Barras por día de calorías, proteína, carbohidratos o grasa, con la línea de tu objetivo; días sin datos como huecos, no como 0.', 'Tocar una barra muestra ese día; si no, medias solo de días registrados.', 'Lista de días: abrir cualquiera para verlo o editarlo.'], try: 'Diary → Week → toca una barra.' },
    { n: 7, name: 'Importar recetas', built: true, items: ['Primer mecanismo: pegar el texto de una receta (o «Paste from Clipboard») → se abre el editor con todo relleno para revisar antes de guardar.', 'Reconoce título, raciones, tiempo, ingredientes, pasos numerados, kcal/proteína/carbohidratos/grasa y la URL de origen (español o inglés).', 'Avisa de lo que falta o hay que comprobar (p. ej. «Check that the nutrition values are per serving»). Nunca inventa valores.', 'Después, uno a uno: webs de recetas, archivos (TXT, PDF, DOCX) y creadores guardados.'], try: 'Recipes → icono de importar → pega una receta copiada de cualquier web.' },
    { n: 8, name: 'Agua y notificaciones', built: true, items: ['Agua opcional (Profile → Track Water): botones +250/+330/+500 ml en Home y Diary; cada registro se puede quitar si te equivocas.', 'Objetivo diario de agua (no cuenta calorías).', 'Profile → Reminders & Meal Times: horas de cada comida (también deciden la «próxima comida» de Home), recordatorios de comidas, de agua cada 1–4 h y resumen diario. Solo con tu permiso.'], try: 'Home → +500 ml → Remove.' },
    { n: 9, name: 'Biblioteca compartida', built: true, items: ['Profile → Choose Shared Folder: una carpeta de iCloud Drive compartida desde Archivos con el Apple ID de la otra persona. Solo se escriben recetas.', 'Se sincroniza al abrir NutriFit y con «Sync Now»; muestra la última sincronización y el resultado.', 'Si la misma receta se cambió en los dos iPhone: aviso en la receta para elegir «Keep This iPhone\'s Version» o «Use the Other iPhone\'s Version».', 'Borrar se comparte; si el otro la editó mientras tanto, se conserva.', 'Copia de seguridad (archivo) y restauración con confirmación.'], try: 'Profile → Choose Shared Folder → Show Example Conflict.' },
  ];
  function panelHTML() {
    const ph = PHASES.find((p) => p.n === state.phase);
    const notes = state.notes || {};
    return `<div class="pcard">
      <h2>Fase ${ph.n}: ${esc(ph.name)} ${ph.built ? '<span class="tag ok">Construida</span>' : '<span class="tag pro">Propuesta, no construida</span>'}</h2>
      <p class="lead">${ph.built ? 'Así está la app en esta fase: mismos textos y mismos cálculos.' : 'Así podría quedar. Cambiarla ahora no cuesta nada.'} Se ve todo lo de esta fase y lo de las anteriores.</p>
      <ul>${ph.items.map((i) => `<li>${esc(i)}</li>`).join('')}</ul>
      <p class="try"><b>Prueba:</b> ${esc(ph.try)}</p>
    </div>
    <div class="pcard">
      <h2>Notas de la fase ${ph.n}</h2>
      <p class="lead">Qué mejorarías, qué sobra o qué falta. Se guardan en este navegador.</p>
      <textarea id="notes-${ph.n}" class="notes" data-note="${ph.n}" rows="6" placeholder="Ej.: el botón Add to Diary debería estar arriba…">${esc(notes[ph.n] || '')}</textarea>
      <div class="pbtns"><button data-p="copyNotes">Copiar todas las notas</button><span id="copied" class="muted small"></span></div>
    </div>
    <div class="pcard">
      <h2>Datos de prueba</h2>
      <p class="lead">Viene con un perfil (Juan), nueve recetas y dos semanas de diario de ejemplo.</p>
      <div class="pbtns"><button data-p="reset">Restablecer ejemplo</button><button data-p="firstRun">Ver primera vez</button></div>
    </div>`;
  }
  function selectorHTML() {
    return PHASES.map((p) => `<button class="ph ${p.n === state.phase ? 'on' : ''} ${p.built ? '' : 'future'}" data-p="phase" data-n="${p.n}"><b>${p.n}</b><span>${esc(p.name)}</span></button>`).join('');
  }

  // ---------- Render and events ----------
  function render() {
    const phone = document.getElementById('phone');
    const scrollers = [...phone.querySelectorAll('.content')].map((el) => el.scrollTop);
    phone.innerHTML = phoneHTML();
    [...phone.querySelectorAll('.content')].forEach((el, i) => { if (scrollers[i] !== undefined) el.scrollTop = scrollers[i]; });
    document.getElementById('phases').innerHTML = selectorHTML();
    document.getElementById('panel').innerHTML = panelHTML();
    save();
  }
  function boot() {
    const phone = document.getElementById('phone');
    phone.addEventListener('click', (ev) => {
      const el = ev.target.closest('[data-a]');
      if (!el || !phone.contains(el)) return;
      ev.preventDefault();
      const act = A[el.dataset.a];
      if (!act) return;
      const before = ui.tab;
      act(el.dataset, el);
      if (el.dataset.a === 'tab' && before !== ui.tab) phone.querySelectorAll('.content').forEach((c) => { c.scrollTop = 0; });
      render();
    });
    phone.addEventListener('input', (ev) => {
      const el = ev.target;
      if (!el.dataset.b) return;
      setBound(el);
      if (el.dataset.r || el.type === 'checkbox' || el.tagName === 'SELECT') { render(); return; }
      const names = new Set();
      if (el.dataset.live) names.add(el.dataset.live);
      if (['a.qty'].includes(el.dataset.b)) names.add('amountPreview');
      refreshLive([...names]);
    });
    phone.addEventListener('change', (ev) => {
      const el = ev.target;
      if (el.dataset.b && (el.tagName === 'SELECT' || el.type === 'date' || el.type === 'time')) { setBound(el); render(); return; }
      if (el.dataset.file && el.files && el.files[0]) readFile(el.dataset.file, el.files[0]);
    });
    phone.addEventListener('keydown', (ev) => {
      if (ev.key === 'Enter' && ev.target.dataset.b === 'setup.name') { A.createFirstProfile(); render(); }
    });
    document.addEventListener('click', (ev) => {
      const el = ev.target.closest('[data-p]');
      if (!el) return;
      const k = el.dataset.p;
      if (k === 'phase') { state.phase = Number(el.dataset.n); ui.sheets = []; ui.dialog = null; Object.keys(ui.stacks).forEach((t) => { ui.stacks[t] = []; }); if (!P(6)) ui.root.diary.view = 'day'; }
      if (k === 'reset') { const phase = state.phase; const notes = state.notes; state = seed(); state.phase = phase; state.notes = notes; ui.sheets = []; ui.tab = 'home'; Object.keys(ui.stacks).forEach((t) => { ui.stacks[t] = []; }); }
      if (k === 'firstRun') { state.profiles = []; state.activeId = null; state.diary = []; state.water = []; ui.sheets = []; ui.tab = 'home'; }
      if (k === 'copyNotes') {
        const text = PHASES.filter((p) => (state.notes || {})[p.n]).map((p) => `Fase ${p.n} (${p.name}):\n${state.notes[p.n]}`).join('\n\n') || 'Sin notas.';
        const done = (msg) => { const c = document.getElementById('copied'); if (c) c.textContent = msg; };
        if (navigator.clipboard) navigator.clipboard.writeText(text).then(() => done('Copiadas.'), () => done('No se pudo copiar; selecciona el texto a mano.'));
        return;
      }
      render();
    });
    document.addEventListener('input', (ev) => {
      if (ev.target.dataset.note) { state.notes = state.notes || {}; state.notes[ev.target.dataset.note] = ev.target.value; save(); }
    });
    render();
  }
  function readFile(kind, file) {
    const reader = new FileReader();
    if (kind === 'photo') {
      reader.onload = () => {
        const img = new Image();
        img.onload = () => {
          const k = Math.min(1, 900 / Math.max(img.width, img.height));
          const c = document.createElement('canvas'); c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
          c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
          topSheet().d.image = c.toDataURL('image/jpeg', 0.75); render();
        };
        img.src = reader.result;
      };
      reader.readAsDataURL(file);
    } else {
      reader.onload = () => { openImported(parseRecipeText(String(reader.result))); render(); };
      reader.readAsText(file);
    }
  }

  // Exposed for the smoke test (preview/app.test.js).
  window.NFApp = { A, ui, get state() { return state; }, set state(s) { state = s; }, phoneHTML, panelHTML, seed, topSheet, LIVE, setBound };
  if (typeof document !== 'undefined' && document.getElementById && document.getElementById('phone')) boot();
})();
