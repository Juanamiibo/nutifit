// Checks that the web preview computes the same numbers as the Swift tests.
// Usage: node preview/logic.test.js
global.window = {};
require('./catalog.js');
const NF = require('./logic.js');
const catalog = window.NUTRIFIT_CATALOG;
const food = (id) => catalog.find((f) => f.id === id);
let failures = 0;
const near = (a, b, t = 1e-9) => Math.abs(a - b) <= t;
function check(name, ok) {
  if (!ok) { failures += 1; console.log('FAIL', name); }
}

const L = NF.parseLine;
check('parse 200 g chickpeas', JSON.stringify(L('200 g chickpeas')) === JSON.stringify({ quantity: 200, unit: 'g', name: 'chickpeas' }));
check('parse 1 1/2 cups flour', L('1 1/2 cups flour').quantity === 1.5 && L('1 1/2 cups flour').unit === 'cup');
check('parse 200 gramos de garbanzos', L('200 gramos de garbanzos').name === 'garbanzos' && L('200 gramos de garbanzos').unit === 'g');
check('parse 1½ cups', L('1½ cups rice').quantity === 1.5);
check('parse 200g rice', L('200g rice').unit === 'g' && L('200g rice').quantity === 200);
check('parse 2-3 tomatoes kept', L('2-3 tomatoes').quantity === null && L('2-3 tomatoes').name === '2-3 tomatoes');
check('format thirds', NF.formatQuantity(1 / 3) === '1/3' && NF.formatQuantity(5 / 3) === '1 2/3');

const chicken = food('usda:171077'); const milk = food('usda:171265'); const oil = food('usda:171413');
const egg = food('usda:171287'); const rice = food('usda:168877');
const n1 = NF.ingredientNutrition(L('150 g chicken breast'), chicken);
check('150 g chicken = 180 kcal', near(n1.n.kcal, 180) && near(n1.n.p, 33.75) && !n1.est);
const n2 = NF.ingredientNutrition(L('250 ml milk'), milk);
check('250 ml milk ≈ 157.3', near(n2.n.kcal, 157.3, 0.1) && n2.est);
const n3 = NF.ingredientNutrition(L('1 tbsp olive oil'), oil);
check('1 tbsp oil ≈ 121.06', near(n3.n.kcal, 121.06, 0.05));
check('2 eggs = 143', near(NF.ingredientNutrition(L('2 eggs'), egg).n.kcal, 143));
check('salt to taste pending', NF.ingredientNutrition(L('Salt to taste'), food('usda:173468')).pending === 'noQuantity');
check('cup onion needs density', NF.ingredientNutrition(L('1 cup onion'), food('usda:170000')).pending === 'needsDensity');
const calc = NF.calculate([{ line: L('150 g chicken breast'), food: chicken }, { line: L('100 g rice'), food: rice }]);
check('recipe complete 545', calc.status === 'complete' && near(calc.total.kcal, 545));

check('search garbanzos cocidos', NF.searchCatalog(catalog, 'garbanzos cocidos')[0].id === 'usda:173757');
check('search huevos', NF.searchCatalog(catalog, 'huevos')[0].id === 'usda:171287');
check('search Pechuga de pollo', NF.searchCatalog(catalog, 'Pechuga de pollo')[0].id === 'usda:171077');
check('search chicken', NF.searchCatalog(catalog, 'chicken')[0].id === 'usda:171077');

check('kcal format', NF.kcal(430.5) === '431 kcal' && NF.kcal(2500) === '2,500 kcal');
check('grams format', NF.grams(12.35) === '12.4 g' && NF.grams(8) === '8.0 g');

const log = NF.logCalc({ type: 'food', food: milk }, 250, 'ml');
check('diary milk estimated', log.status === 'estimated' && near(log.n.kcal, 157.3, 0.1));
check('diary units milk', JSON.stringify(NF.diaryUnits({ type: 'food', food: milk })) === '["g","ml"]');
catalog.forEach((f) => NF.diaryUnits({ type: 'food', food: f }).forEach((u) => {
  try { NF.logCalc({ type: 'food', food: f }, 1, u); } catch (e) { check(`unit ${u} for ${f.name}`, false); }
}));
check('duplicate same title', NF.isDuplicate({ title: 'Lentil Stew', ingredients: [] }, { title: '  lentil   stew', ingredients: [] }));
check('not duplicate', !NF.isDuplicate({ title: 'Chicken curry', ingredients: [] }, { title: 'Beef curry', ingredients: [] }));

console.log(failures ? `${failures} failure(s)` : 'All preview logic checks passed');
process.exit(failures ? 1 : 0);
