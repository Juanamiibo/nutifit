// Port of NutriFitCore (Swift) to JavaScript for the web preview.
// Same rules and numbers as the app: parser, units, nutrition engine, filters,
// duplicates, diary logging and formatting. Checked by preview/logic.test.js.
(function (root) {
  'use strict';

  const MEALS = [
    { id: 'breakfast', name: 'Breakfast' },
    { id: 'lunch', name: 'Lunch' },
    { id: 'snack', name: 'Snack' },
    { id: 'dinner', name: 'Dinner' },
  ];
  const CATEGORIES = [
    { id: 'breakfasts', name: 'Breakfasts' },
    { id: 'meals', name: 'Meals' },
    { id: 'dinners', name: 'Dinners' },
  ];
  const METHODS = [
    { id: 'thermomix', name: 'Thermomix' }, { id: 'airFryer', name: 'Air Fryer' }, { id: 'oven', name: 'Oven' },
    { id: 'stovetop', name: 'Stovetop' }, { id: 'microwave', name: 'Microwave' }, { id: 'grill', name: 'Grill' },
    { id: 'slowCooker', name: 'Slow Cooker' }, { id: 'noCook', name: 'No Cooking' },
  ];
  const STATES = { raw: 'Raw', cooked: 'Cooked', canned: 'Canned', processed: 'Processed', unspecified: 'Not specified' };

  // ---------- Text ----------
  function key(text) {
    return String(text || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
      .split(/\s+/).filter(Boolean).join(' ');
  }

  // ---------- Nutrients ----------
  const zero = () => ({ kcal: 0, p: 0, c: 0, f: 0 });
  const add = (a, b) => ({ kcal: a.kcal + b.kcal, p: a.p + b.p, c: a.c + b.c, f: a.f + b.f });
  const scale = (n, k) => ({ kcal: n.kcal * k, p: n.p * k, c: n.c * k, f: n.f * k });
  const total = (list) => list.reduce(add, zero());
  const valid = (n) => [n.kcal, n.p, n.c, n.f].every((x) => Number.isFinite(x) && x >= 0);

  // ---------- Formatting (rounding only for display) ----------
  const fmtInt = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 });
  const fmt1 = new Intl.NumberFormat('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const roundAway = (x) => Math.sign(x) * Math.round(Math.abs(x));
  const kcal = (x) => `${fmtInt.format(roundAway(x))} kcal`;
  const grams = (x) => `${fmt1.format(roundAway(x * 10) / 10)} g`;
  const summary = (n) => [kcal(n.kcal), `P ${grams(n.p)}`, `C ${grams(n.c)}`, `F ${grams(n.f)}`].join(' · ');

  // ---------- Numbers typed by the user ----------
  function decimal(text, field) {
    const t = String(text || '').trim();
    if (!t) return null;
    if (!/^[0-9.,]+$/.test(t) || (t.match(/[.,]/g) || []).length > 1) throw new Error(`${field}: Enter a number, for example 12.5.`);
    const v = Number(t.replace(',', '.'));
    if (!Number.isFinite(v)) throw new Error(`${field}: Enter a number, for example 12.5.`);
    return v;
  }
  function integer(text, field) {
    const t = String(text || '').trim();
    if (!t) return null;
    if (!/^[0-9]+$/.test(t)) throw new Error(`${field}: Enter a whole number.`);
    return Number(t);
  }
  function numberText(v) {
    if (v === null || v === undefined) return '';
    if (Number.isInteger(v)) return String(v);
    return v.toFixed(3).replace(/0+$/, '').replace(/\.$/, '');
  }

  // ---------- Ingredient lines ----------
  const UNIT_GROUPS = {
    g: ['g', 'gr', 'grs', 'gram', 'grams', 'gramo', 'gramos'],
    kg: ['kg', 'kgs', 'kilo', 'kilos', 'kilogram', 'kilograms', 'kilogramo', 'kilogramos'],
    mg: ['mg'],
    ml: ['ml', 'milliliter', 'milliliters', 'millilitre', 'millilitres', 'mililitro', 'mililitros'],
    cl: ['cl'], dl: ['dl'],
    l: ['l', 'liter', 'liters', 'litre', 'litres', 'litro', 'litros'],
    tsp: ['tsp', 'teaspoon', 'teaspoons', 'cucharadita', 'cucharaditas'],
    tbsp: ['tbsp', 'tablespoon', 'tablespoons', 'cucharada', 'cucharadas'],
    cup: ['cup', 'cups', 'taza', 'tazas'],
    pinch: ['pinch', 'pinches', 'pizca', 'pizcas'],
    clove: ['clove', 'cloves', 'diente', 'dientes'],
    slice: ['slice', 'slices', 'rebanada', 'rebanadas', 'loncha', 'lonchas'],
    can: ['can', 'cans', 'lata', 'latas'],
    piece: ['piece', 'pieces', 'pc', 'pcs', 'unit', 'units', 'unidad', 'unidades', 'ud', 'uds'],
    serving: ['serving', 'servings', 'racion', 'raciones'],
  };
  const UNIT_ALIASES = {};
  Object.entries(UNIT_GROUPS).forEach(([canon, list]) => list.forEach((s) => { UNIT_ALIASES[s] = canon; }));
  const VULGAR = { '½': 0.5, '¼': 0.25, '¾': 0.75, '⅓': 1 / 3, '⅔': 2 / 3, '⅛': 0.125 };

  function parseNumber(token) {
    const last = token.slice(-1);
    if (VULGAR[last] !== undefined) {
      const whole = token.slice(0, -1);
      if (!whole) return VULGAR[last];
      return /^\d+$/.test(whole) ? Number(whole) + VULGAR[last] : null;
    }
    if (token.includes('/')) {
      const parts = token.split('/');
      if (parts.length !== 2 || !/^\d+$/.test(parts[0]) || !/^\d+$/.test(parts[1])) return null;
      const a = Number(parts[0]); const b = Number(parts[1]);
      return a > 0 && b > 0 ? a / b : null;
    }
    if (!/^[0-9][0-9.,]*$/.test(token)) return null;
    const v = Number(token.replace(',', '.'));
    return Number.isFinite(v) && v > 0 ? v : null;
  }
  function formatQuantity(q) {
    if (Number.isInteger(q)) return String(q);
    const thirds = q * 3;
    if (q > 0 && Math.abs(thirds - Math.round(thirds)) < 1e-9) {
      const whole = Math.floor(q); const rem = Math.round(thirds) - whole * 3;
      return whole === 0 ? `${rem}/3` : `${whole} ${rem}/3`;
    }
    return q.toFixed(3).replace(/0+$/, '').replace(/\.$/, '');
  }
  function lineText(l) {
    return [l.quantity != null ? formatQuantity(l.quantity) : null, l.unit, l.name].filter((x) => x != null).join(' ');
  }
  function parseLine(raw) {
    let line = String(raw).trim();
    while (line && '-•*·'.includes(line[0])) line = line.slice(1).trim();
    if (!line) return null;
    const tokens = line.split(/\s+/);
    let quantity = null; let unit = null;
    const n = parseNumber(tokens[0]);
    if (n !== null) {
      quantity = n; tokens.shift();
      const next = tokens[0];
      if (next && (next.includes('/') || next.length === 1)) {
        const f = parseNumber(next);
        if (f !== null && f < 1) { quantity += f; tokens.shift(); }
      }
    } else {
      const m = tokens[0].match(/^([0-9.,]+)(\D.*)$/);
      if (m) {
        const v = parseNumber(m[1]); const u = UNIT_ALIASES[key(m[2])];
        if (v !== null && u) { quantity = v; unit = u; tokens.shift(); }
      }
    }
    if (quantity !== null && unit === null && tokens.length > 1 && UNIT_ALIASES[key(tokens[0])]) {
      unit = UNIT_ALIASES[key(tokens[0])]; tokens.shift();
    }
    if (unit !== null && tokens.length > 1 && ['of', 'de'].includes(key(tokens[0]))) tokens.shift();
    const name = tokens.join(' ');
    if (!name) return { quantity: null, unit: null, name: line };
    return { quantity, unit, name };
  }
  const parseList = (text) => String(text || '').split(/\r?\n/).map(parseLine).filter(Boolean);
  const formatList = (lines) => lines.map(lineText).join('\n');

  // ---------- Units and nutrition engine ----------
  function measure(unit) {
    switch (unit) {
      case null: case undefined: case 'piece': case 'clove': return { kind: 'piece' };
      case 'slice': return { kind: 'slice' };
      case 'g': return { kind: 'mass', f: 1 };
      case 'kg': return { kind: 'mass', f: 1000 };
      case 'mg': return { kind: 'mass', f: 0.001 };
      case 'ml': return { kind: 'volume', f: 1 };
      case 'cl': return { kind: 'volume', f: 10 };
      case 'dl': return { kind: 'volume', f: 100 };
      case 'l': return { kind: 'volume', f: 1000 };
      case 'tsp': return { kind: 'volume', f: 5 };
      case 'tbsp': return { kind: 'volume', f: 15 };
      case 'cup': return { kind: 'volume', f: 250 };
      default: return { kind: 'unsupported', unit };
    }
  }
  const PENDING = {
    notMatched: 'Not matched to a food',
    noQuantity: 'No quantity',
    needsDensity: 'Weight of this volume unknown — use grams',
    needsPieceWeight: 'Weight of one piece unknown',
    needsSliceWeight: 'Weight of one slice unknown',
  };
  const pendingMessage = (r) => (r.startsWith('unsupported:') ? `“${r.slice(12)}” cannot be converted — use grams or ml` : PENDING[r]);

  function amountInBasis(quantity, unit, food) {
    if (!(Number.isFinite(quantity) && quantity > 0)) return { pending: 'noQuantity' };
    let g = null; let ml = null; let est = false;
    const m = measure(unit);
    if (m.kind === 'mass') g = quantity * m.f;
    else if (m.kind === 'volume') { ml = quantity * m.f; est = ['tsp', 'tbsp', 'cup'].includes(unit); }
    else if (m.kind === 'piece') { if (food.pieceGrams == null) return { pending: 'needsPieceWeight' }; g = quantity * food.pieceGrams; est = true; }
    else if (m.kind === 'slice') { if (food.sliceGrams == null) return { pending: 'needsSliceWeight' }; g = quantity * food.sliceGrams; est = true; }
    else return { pending: `unsupported:${m.unit}` };
    if (food.basis === 'per100g') {
      if (g !== null) return { amount: g, est };
      if (food.density == null) return { pending: 'needsDensity' };
      return { amount: ml * food.density, est: true };
    }
    if (ml !== null) return { amount: ml, est };
    if (!food.density) return { pending: 'needsDensity' };
    return { amount: g / food.density, est: true };
  }
  function ingredientNutrition(line, food) {
    if (!food) return { pending: 'notMatched' };
    const a = amountInBasis(line.quantity, line.unit, food);
    if (a.pending) return a;
    return { n: scale(food.per100, a.amount / 100), est: a.est };
  }
  const STATUS = {
    complete: { name: 'Complete', text: 'All ingredients have nutrition data.' },
    estimated: { name: 'Estimated', text: 'All ingredients have data; some amounts were converted using average weights or densities.' },
    partial: { name: 'Partial', text: 'Some ingredients are missing data, so the real values are higher than shown.' },
  };
  function calculate(items) {
    if (!items.length) return null;
    const results = items.map((it) => ingredientNutrition(it.line, it.food));
    const tot = total(results.filter((r) => r.n).map((r) => r.n));
    const pendingCount = results.filter((r) => r.pending).length;
    const status = pendingCount ? 'partial' : results.some((r) => r.est) ? 'estimated' : 'complete';
    return { results, total: tot, status, pendingCount };
  }

  // ---------- Catalog search ----------
  const words = (text) => key(text).split(/[^a-z0-9ñ]+/i).filter(Boolean).map((w) => (w.length > 3 && w.endsWith('s') ? w.slice(0, -1) : w));
  function searchCatalog(catalog, query, limit = 20) {
    const q = words(query);
    if (!q.length) return [];
    const phrase = q.join(' ');
    return catalog.map((food) => {
      let best = 0;
      [food.name, ...food.aliases].map(words).forEach((name) => {
        const joined = name.join(' ');
        if (joined === phrase) best = Math.max(best, 100);
        else if (joined.startsWith(phrase)) best = Math.max(best, 80);
        else if (q.every((w) => name.some((x) => x.startsWith(w)))) best = Math.max(best, 60);
        else if (q.every((w) => joined.includes(w))) best = Math.max(best, 40);
      });
      return { food, best };
    }).filter((x) => x.best > 0)
      .sort((a, b) => (b.best - a.best) || (a.food.name < b.food.name ? -1 : a.food.name > b.food.name ? 1 : 0))
      .slice(0, limit).map((x) => x.food);
  }

  // ---------- Recipes ----------
  function recipeNutrition(r) {
    if (!r.nutrition) return null;
    const v = r.nutrition.values; const s = Math.max(r.servings, 1);
    return r.nutrition.basis === 'wholeRecipe'
      ? { total: v, perServing: scale(v, 1 / s) }
      : { total: scale(v, s), perServing: v };
  }
  function filterRecipes(recipes, f) {
    const q = key(f.search || '').split(' ').filter(Boolean);
    return recipes.filter((r) => {
      if (f.scope === 'favorites' && !r.favorite) return false;
      if (f.scope && f.scope !== 'all' && f.scope !== 'favorites' && !(r.meals || []).includes(f.scope)) return false;
      if (f.prepMethod && r.prepMethod !== f.prepMethod) return false;
      if (f.maxPrep != null && (r.prepMinutes == null || r.prepMinutes > f.maxPrep)) return false;
      const limits = [f.maxKcal, f.minProtein, f.maxCarbs, f.maxFat];
      if (limits.some((x) => x != null)) {
        const n = recipeNutrition(r);
        if (!n) return false;
        const ps = n.perServing;
        if (f.maxKcal != null && ps.kcal > f.maxKcal) return false;
        if (f.minProtein != null && ps.p < f.minProtein) return false;
        if (f.maxCarbs != null && ps.c > f.maxCarbs) return false;
        if (f.maxFat != null && ps.f > f.maxFat) return false;
      }
      if (q.length) {
        const hay = key([r.title, r.summary, ...r.ingredients.map((i) => i.name)].join(' '));
        if (!q.every((w) => hay.includes(w))) return false;
      }
      return true;
    }).sort((a, b) => a.title.localeCompare(b.title, 'en', { sensitivity: 'base', numeric: true }));
  }
  const STOP = new Set(['and', 'with', 'the', 'for', 'con', 'del', 'los', 'las', 'una', 'para']);
  const titleWords = (t) => new Set(key(t).split(/[^a-z0-9]+/).filter((w) => w.length >= 3 && !STOP.has(w)));
  function jaccard(a, b) {
    const u = new Set([...a, ...b]);
    if (!u.size) return 0;
    let i = 0; a.forEach((x) => { if (b.has(x)) i += 1; });
    return i / u.size;
  }
  function isDuplicate(a, b) {
    const ta = key(a.title); const tb = key(b.title);
    if (ta && ta === tb) return true;
    const ts = jaccard(titleWords(a.title), titleWords(b.title));
    const ia = new Set(a.ingredients.map((i) => key(i.name))); const ib = new Set(b.ingredients.map((i) => key(i.name)));
    if (ia.size >= 2 && ib.size >= 2) return ts >= 0.5 && jaccard(ia, ib) >= 0.6;
    return ts >= 0.6;
  }

  // ---------- Diary ----------
  function diaryUnits(source) {
    if (source.type !== 'food') return ['serving'];
    const food = source.food; const units = [];
    if (food.basis === 'per100g') { units.push('g'); if (food.density != null) units.push('ml'); }
    else { units.push('ml'); if (food.density != null) units.push('g'); }
    if (food.pieceGrams != null) units.push('piece');
    if (food.sliceGrams != null) units.push('slice');
    return units;
  }
  const defaultQuantity = (unit) => (unit === 'g' || unit === 'ml' ? 100 : 1);
  function unitName(unit, q = 2) {
    if (unit === 'serving') return q === 1 ? 'serving' : 'servings';
    if (unit === 'piece') return q === 1 ? 'piece' : 'pieces';
    if (unit === 'slice') return q === 1 ? 'slice' : 'slices';
    return unit;
  }
  const amountText = (q, unit) => `${numberText(q)} ${unitName(unit, q)}`;
  function logCalc(source, quantity, unit) {
    if (!(Number.isFinite(quantity) && quantity > 0 && quantity <= 10000)) throw new Error('Amount: Enter an amount greater than 0.');
    if (source.type === 'food') {
      const r = ingredientNutrition({ quantity, unit, name: source.food.name }, source.food);
      if (r.pending) throw new Error(`Amount: ${pendingMessage(r.pending)}`);
      return { n: r.n, status: r.est ? 'estimated' : 'complete' };
    }
    if (unit !== 'serving') throw new Error('Amount: Logged in servings.');
    return { n: scale(source.perServing, quantity), status: source.status || 'complete' };
  }
  function daySummary(entries) {
    const byMeal = {}; MEALS.forEach((m) => { byMeal[m.id] = zero(); });
    entries.forEach((e) => { byMeal[e.meal] = add(byMeal[e.meal], e.n); });
    return {
      total: total(entries.map((e) => e.n)), byMeal, count: entries.length,
      partial: entries.some((e) => e.status === 'partial'), estimated: entries.some((e) => e.status === 'estimated'),
    };
  }
  function suggestedMeal(date = new Date()) {
    const h = date.getHours();
    return h < 11 ? 'breakfast' : h < 16 ? 'lunch' : h < 19 ? 'snack' : 'dinner';
  }
  // ---------- Goals, preferences and suggestions (Phase 5) ----------
  const prefItems = (text) => String(text || '').split(/[,\n]/).map((x) => x.trim()).filter(Boolean);
  function dislikedMatches(disliked, texts) {
    const hay = ` ${texts.map(key).join(' ')} `;
    return disliked.filter((item) => {
      const k = key(item); if (!k) return false;
      const stems = [k];
      if (k.endsWith('es') && k.length > 4) stems.push(k.slice(0, -2));
      if (k.endsWith('s') && k.length > 3) stems.push(k.slice(0, -1));
      return stems.some((s) => hay.includes(s));
    });
  }
  const SHARES = { breakfast: 0.25, lunch: 0.35, snack: 0.10, dinner: 0.30 };
  function remaining(targets, consumed) {
    if (!targets.kcal) return null;
    return { kcal: Math.max(targets.kcal - consumed.kcal, 0), p: Math.max((targets.p || 0) - consumed.p, 0), c: Math.max((targets.c || 0) - consumed.c, 0), f: Math.max((targets.f || 0) - consumed.f, 0) };
  }
  function mealBudget(meal, remainingMeals, targets, consumed) {
    const left = remaining(targets, consumed);
    if (!left || !remainingMeals.includes(meal)) return null;
    const share = remainingMeals.reduce((a, m) => a + SHARES[m], 0);
    return scale(left, SHARES[meal] / share);
  }
  function fitError(n, b, t) {
    const parts = [];
    const add = (a, w, floor, weight) => parts.push([Math.min(Math.abs(a - w) / Math.max(w, floor), 1), weight]);
    add(n.kcal, b.kcal, 100, 2);
    if (t.p) add(n.p, b.p, 10, 1.5);
    if (t.c) add(n.c, b.c, 10, 1);
    if (t.f) add(n.f, b.f, 10, 1);
    const w = parts.reduce((a, x) => a + x[1], 0);
    return parts.reduce((a, x) => a + x[0] * x[1], 0) / w;
  }
  const suits = (c, meal) => (c.meals || []).includes(meal);
  function suggest(meal, budget, targets, candidates, limit = 3) {
    if (budget.kcal < 50) return [];
    const best = [];
    candidates.forEach((c) => {
      if (c.disliked.length || !(c.perServing.kcal > 0)) return;
      let top = null;
      [0.5, 1, 1.5, 2].forEach((s) => {
        const n = scale(c.perServing, s);
        let fit = 1 - fitError(n, budget, targets) - Math.abs(s - 1) * 0.04 + (suits(c, meal) ? 0.08 : 0);
        fit = Math.min(Math.max(fit, 0), 1);
        if (!top || fit > top.fit) top = { id: c.id, title: c.title, servings: s, n, fit };
      });
      if (top && top.fit >= 0.5) best.push(top);
    });
    return best.sort((a, b) => (b.fit - a.fit) || a.title.localeCompare(b.title)).slice(0, limit);
  }

  // Next meal to propose (MealSchedule.upcomingMeal).
  const SCHEDULE = { breakfast: 8 * 60 + 30, lunch: 14 * 60, snack: 17 * 60 + 30, dinner: 21 * 60 };
  function upcomingMeal(date, logged) {
    const now = date.getHours() * 60 + date.getMinutes();
    const remaining = MEALS.map((m) => m.id).filter((m) => !logged.has(m)).sort((a, b) => SCHEDULE[a] - SCHEDULE[b]);
    return remaining.find((m) => SCHEDULE[m] + 90 >= now) || remaining[remaining.length - 1] || null;
  }
  const mealTagText = (meals) => MEALS.filter((m) => (meals || []).includes(m.id)).map((m) => m.name).join(', ');

  // Days as yyyymmdd integers, like DayKey.
  const dayKey = (d = new Date()) => d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();
  const dayDate = (k) => new Date(Math.floor(k / 10000), Math.floor(k / 100) % 100 - 1, k % 100);
  const addDays = (k, n) => { const d = dayDate(k); d.setDate(d.getDate() + n); return dayKey(d); };

  const api = {
    MEALS, CATEGORIES, METHODS, STATES, upcomingMeal, mealTagText, prefItems, dislikedMatches, mealBudget, suggest, STATUS, key, zero, add, scale, total, valid, kcal, grams, summary, roundAway,
    decimal, integer, numberText, parseLine, parseList, formatList, lineText, formatQuantity,
    ingredientNutrition, calculate, pendingMessage, searchCatalog, recipeNutrition, filterRecipes, isDuplicate,
    diaryUnits, defaultQuantity, unitName, amountText, logCalc, daySummary, suggestedMeal, dayKey, dayDate, addDays,
  };
  root.NF = api;
  if (typeof module !== 'undefined') module.exports = api;
})(typeof window !== 'undefined' ? window : globalThis);
