// Smoke test of the web preview without a browser: renders every screen and
// sheet in every phase and runs the main actions. Usage: node preview/app.test.js
global.window = global;
require('./catalog.js');
require('./logic.js');
require('./app.js');
const { A, ui, phoneHTML, panelHTML, topSheet, LIVE, setBound } = window.NFApp;
let failures = 0;
const step = (name, fn) => {
  try { fn(); } catch (e) { failures += 1; console.log('FAIL', name, '-', e.stack.split('\n').slice(0, 3).join(' | ')); }
};
const html = () => phoneHTML() + panelHTML();
const expect = (name, cond) => { if (!cond) { failures += 1; console.log('FAIL', name); } };
const bind = (b, value, ctx) => setBound({ dataset: { b, ctx }, value, type: 'text' });
const S = () => window.NFApp.state;

for (let phase = 1; phase <= 9; phase += 1) {
  S().phase = phase;
  ['home', 'recipes', 'diary', 'profile'].forEach((tab) => step(`phase ${phase} tab ${tab}`, () => { A.tab({ v: tab }); html(); }));
}
S().phase = 9;
const lentils = S().recipes.find((r) => r.title === 'Lentejas con chorizo');
const chicken = S().recipes.find((r) => r.title === 'Pollo con arroz');

step('home shows today total', () => { A.tab({ v: 'home' }); expect('home has kcal', /kcal/.test(phoneHTML())); });
step('recipe detail + calc', () => {
  A.tab({ v: 'recipes' }); A.openRecipe({ id: chicken.id });
  const h = phoneHTML();
  expect('chicken offers Use Calculated Values', h.includes('Use Calculated Values'));
  A.useCalc({ id: chicken.id });
  expect('chicken calculated', chicken.nutritionSource === 'calculated' && chicken.calcStatus === 'estimated');
  A.back();
});
step('lentils partial', () => { A.openRecipe({ id: lentils.id }); expect('lentils partial', phoneHTML().includes('Partial')); A.back(); });
step('link ingredient', () => {
  A.openRecipe({ id: chicken.id }); A.openLink({ id: chicken.id, i: 0 });
  bind('query', 'pechuga de pollo'); expect('link results', LIVE.linkResults().includes('Chicken breast')); html();
  A.offPreview(); html();
  A.pushManual(); bind('m.kcal', '100'); bind('m.p', '20'); bind('m.c', '1'); bind('m.f', '2'); html();
  A.useManual(); expect('manual linked', chicken.ingredients[0].food.reference === 'Entered manually');
  A.back();
});
step('editor create + duplicate', () => {
  A.openEditor({}); bind('title', 'pollo con ARROZ'); bind('kcal', '400'); bind('p', '30'); bind('c', '40'); bind('f', '10');
  expect('editor foot', LIVE.editorFoot().includes('Whole recipe'));
  A.saveRecipe(); expect('duplicate sheet', topSheet() && topSheet().type === 'duplicates'); html();
  A.saveAnyway(); expect('saved', S().recipes.filter((r) => /pollo con arroz/i.test(r.title)).length === 2);
});
step('editor validation', () => { A.openEditor({}); A.saveRecipe(); expect('error shown', ui.error && ui.error.startsWith('Title')); html(); A.closeError(); A.closeSheet(); });
step('edit keeps exact values', () => {
  A.openEditor({ id: lentils.id }); const before = JSON.stringify(lentils.nutrition.values);
  bind('title', 'Lentejas con chorizo (light)'); A.saveRecipe();
  expect('exact values kept', JSON.stringify(lentils.nutrition.values) === before && lentils.nutritionSource === 'calculated');
  expect('links kept', lentils.ingredients[0].food !== null);
});
step('filters', () => {
  A.openFilters(); bind('maxKcal', '300'); A.applyFilters(); html();
  expect('filtered list', !LIVE.recipeList().includes('Lentejas'));
  A.clearFilters(); bind('recipes.search', 'oats', 'root'); expect('search', LIVE.recipeList().includes('Overnight oats')); bind('recipes.search', '', 'root');
});
step('favorite + delete', () => {
  const r = S().recipes[S().recipes.length - 1]; A.toggleFav({ id: r.id }); expect('fav', r.favorite);
  A.openRecipe({ id: r.id }); A.recipeMenu({ id: r.id }); html(); A.dialogAction({ i: 1 }); html(); A.dialogAction({ i: 0 });
  expect('deleted', !S().recipes.includes(r));
});
step('diary add recipe (default kind)', () => {
  A.tab({ v: 'diary' }); A.today(); const before = S().diary.length;
  A.openAdd({ meal: 'lunch' }); expect('recipes is default', topSheet().d.kind === 'recipes');
  bind('query', 'oats'); expect('recipe results', LIVE.addResults().includes('Overnight oats')); html();
  const oats = S().recipes.find((r) => r.title === 'Overnight oats');
  A.pickRecipe({ id: oats.id }); html();
  expect('servings unit', topSheet().stack[0].d.unit === 'serving');
  A.quick({ v: 1.5 }); A.saveEntry(); expect('logged', S().diary.length === before + 1);
});
step('method filter', () => {
  A.tab({ v: 'recipes' }); A.openFilters(); bind('prepMethod', 'airFryer'); A.applyFilters();
  expect('air fryer only', LIVE.recipeList().includes('Patatas en air fryer') && !LIVE.recipeList().includes('Lentejas'));
  A.clearFilters(); A.tab({ v: 'diary' });
});
step('suggestions on home', () => {
  A.tab({ v: 'home' }); const h = phoneHTML();
  expect('next meal shown', h.includes('Next: '));
  expect('disliked not suggested', !/Next: [\s\S]*Risotto de champiñones[\s\S]*Today's Meals/.test(h));
  const m = h.match(/data-a="logSuggestion" data-id="([^"]+)" data-meal="([^"]+)" data-servings="([^"]+)"/);
  expect('suggestion button', !!m);
  if (m) { const before = S().diary.length; A.logSuggestion({ id: m[1], meal: m[2], servings: m[3] }); html(); A.saveEntry(); expect('suggestion logged', S().diary.length === before + 1); }
});
step('disliked recipes hidden in library', () => {
  A.tab({ v: 'recipes' });
  expect('risotto hidden', !LIVE.recipeList().includes('Risotto de champiñones') && LIVE.recipeList().includes('Show 1 hidden recipe'));
  A.toggleDisliked(); expect('risotto shown with reason', LIVE.recipeList().includes("Contains mushrooms · a food you don't like"));
  A.toggleDisliked(); A.tab({ v: 'diary' });
});
step('meal tags', () => {
  A.tab({ v: 'recipes' }); A.scope({ v: 'snack' }); expect('snack scope', LIVE.recipeList().includes('Overnight oats') && !LIVE.recipeList().includes('Tortilla'));
  A.scope({ v: 'all' });
  A.openEditor({}); A.toggleTag({ v: 'lunch' }); A.toggleTag({ v: 'dinner' }); A.toggleTag({ v: 'lunch' }); bind('title', 'Tag test'); A.saveRecipe();
  const t = S().recipes.find((r) => r.title === 'Tag test'); expect('tags saved', t && JSON.stringify(t.meals) === '["dinner"]');
  A.tab({ v: 'diary' });
});
step('diary edit + delete', () => {
  const e = S().diary[S().diary.length - 1];
  A.editEntry({ id: e.id }); html(); A.quick({ v: 2 }); A.saveEntry(); expect('edited', Math.abs(e.n.kcal - 2 * e.source.perServing.kcal) < 1e-9);
  A.editEntry({ id: e.id }); A.deleteEntry(); html(); A.dialogAction({ i: 0 }); expect('entry deleted', !S().diary.includes(e));
});
step('diary custom + recipes + manual', () => {
  A.openAdd({ meal: 'dinner' }); A.segment({ b: 'kind', v: 'custom' }); html();
  bind('cname', 'Restaurant'); bind('ckcal', '800'); bind('cp', '30'); bind('cc', '50'); bind('cf', '40'); A.addCustom();
  A.openAdd({ meal: 'snack' }); A.segment({ b: 'kind', v: 'recipes' }); html(); A.pickRecipe({ id: lentils.id }); html(); A.saveEntry();
  expect('custom + recipe logged', S().diary.some((e) => e.name === 'Restaurant'));
});
step('history views', () => {
  A.segment({ b: 'diary.view', v: 'week' }); expect('week chart', phoneHTML().includes('chart'));
  const m = phoneHTML().match(/data-a="selectBar" data-day="(\d+)"/); expect('bars clickable', !!m);
  if (m) { A.selectBar({ day: m[1] }); expect('selected day shown', phoneHTML().includes('Open This Day') && !phoneHTML().includes('Daily Average')); A.clearBar(); expect('averages back', phoneHTML().includes('Daily Average')); }
  A.segment({ b: 'diary.metric', v: 'p' }); expect('protein metric', phoneHTML().includes('Protein · last 7 days'));
  A.segment({ b: 'diary.view', v: 'month' }); html();
  if (m) { A.openDay({ day: m[1] }); expect('day opened', ui.root.diary.view === 'day' && ui.root.diary.day === Number(m[1])); }
  A.today(); A.day({ n: -1 }); html(); A.today();
});
step('add recipe to diary from detail', () => { A.tab({ v: 'recipes' }); A.openRecipe({ id: lentils.id }); A.addRecipeToDiary({ id: lentils.id }); expect('cancel shown', phoneHTML().includes('Cancel')); A.saveEntry(); A.back(); });
step('profiles', () => {
  A.tab({ v: 'profile' }); html(); A.openGoals(); bind('kcal', '2400'); A.saveGoals(); html();
  A.addWater({ ml: 250 }); A.chooseFolder(); A.syncNow(); A.showConflict(); html(); A.resolveConflict(); A.backupNow(); A.restoreBackup(); A.closeDialog();
  expect('no add profile', !phoneHTML().includes('Add Profile'));
  A.openGoals(); bind('newDisliked', 'lentejas, olives'); A.addDisliked(); A.removeDisliked({ i: 0 }); A.saveGoals();
  expect('disliked list edited', S().profiles[0].dislikes === 'lentejas, olives');
  const w = S().water[S().water.length - 1]; A.removeWater({ id: w.id }); expect('water removed', !S().water.includes(w));
  A.deleteMyProfile(); html(); A.dialogAction({ i: 0 }); expect('profile deleted', S().profiles.length === 0); html();
  bind('setup.name', 'Juan'); A.createFirstProfile();
});
step('import', () => {
  A.tab({ v: 'recipes' }); A.openImport(); html();
  bind('text', 'Hummus casero\n4 raciones · 10 min\n400 g garbanzos cocidos\n2 cucharadas de tahini\n1 diente de ajo\nTriturar todo con el zumo de limón y servir.');
  A.parseImport(); const s = topSheet(); expect('import editor', s.type === 'editor' && s.d.title === 'Hummus casero' && s.d.servings === 4 && s.d.ingredients.split('\n').length === 3);
  html(); A.closeSheet(); A.openImport(); A.creators(); bind('cname', 'Chef'); bind('curl', 'https://example.com/chef'); A.addCreator(); html(); A.closeSheet();
  A.openImport(); bind('url', 'https://www.instagram.com/p/x'); A.readLink(); html(); A.closeSheet();
});
step('first run', () => { S().profiles = []; S().activeId = null; html(); bind('setup.name', 'Ana'); A.createFirstProfile(); expect('profile created', S().profiles.length === 1); html(); });

console.log(failures ? `${failures} failure(s)` : 'All preview smoke checks passed');
process.exit(failures ? 1 : 0);
