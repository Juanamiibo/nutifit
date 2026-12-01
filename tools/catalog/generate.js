// node generate.js usda_extract.json selection.json out.swift
// Builds FoodCatalogData.swift from USDA FoodData Central SR Legacy (April 2018 release).
const fs = require('fs');
const extract = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const selection = JSON.parse(fs.readFileSync(process.argv[3], 'utf8')).filter(s => s[2] !== '-');

// Portion chosen as "one piece" (count units: "2 eggs", "1 clove garlic").
const piece = {
  'egg-raw': /^large$/, 'egg-boiled': /^large$/, 'egg-white-raw': /^large$/,
  'tomato-raw': /^medium whole/, 'onion-raw': /^medium/, 'garlic-raw': /^clove$/,
  'potato-raw': /^Potato medium/, 'potato-boiled': /^medium/, 'sweet-potato-raw': /^sweetpotato/,
  'sweet-potato-baked': /^medium/, 'carrot-raw': /^medium$/, 'pepper-red-raw': /^medium/,
  'pepper-green-raw': /^medium/, 'zucchini-raw': /^medium$/, 'mushrooms-raw': /^medium$/,
  'avocado': /^avocado/, 'cucumber-raw': /^cucumber/, 'leek-raw': /^leek$/, 'celery-raw': /^stalk/,
  'corn-sweet-raw': /^ear, medium/, 'banana': /^medium/, 'apple': /^medium/, 'orange': /^fruit/,
  'strawberries': /^medium/, 'pear': /^medium$/, 'kiwi': /^fruit/, 'mango': /^fruit/, 'peach': /^medium/,
  'dates': /^date/, 'almonds': /^almond$/, 'olives': /^large$/, 'tortilla-flour': /^tortilla \(approx 7-8/,
  'tortilla-corn': /^tortilla$/, 'chorizo': /^link/, 'chicken-thigh-raw': /^thigh/
};
// Portion chosen as "one slice".
const slice = {
  'bread-white': /^slice$/, 'bread-whole-wheat': /^slice$/, 'ham-sliced': /^slice$/, 'bacon-raw': /^slice raw$/,
  'cheese-cheddar': /^slice \(1 oz\)$/, 'tomato-raw': /^slice, medium/, 'onion-raw': /^slice, medium/,
  'pineapple': /^slice \(3-1\/2/, 'zucchini-raw': /^slice$/, 'mushrooms-raw': /^slice$/, 'carrot-raw': /^slice$/
};
// Volume measures accepted for density (ml per unit). Only plain measures, no "chopped", "packed", etc.
const volumeML = { 'fl oz': 29.5735, 'cup': 236.588, 'tbsp': 14.7868, 'tablespoon': 14.7868, 'tsp': 4.92892 };

const swiftString = s => JSON.stringify(s); // valid Swift string literal for these ASCII/UTF-8 names
const num = x => { const s = String(+x.toPrecision(6)); return s.includes('.') || s.includes('e') ? s : s + '.0'; };

const ids = new Set();
const entries = [];
for (const [fdc, key, name, state, aliases] of selection) {
  const e = extract[fdc];
  if (!e || !e.nut) throw new Error('missing ' + fdc);
  for (const k of ['kcal', 'protein', 'carbs', 'fat']) if (typeof e.nut[k] !== 'number' || isNaN(e.nut[k])) throw new Error(key + ' missing ' + k);
  if (ids.has(key)) throw new Error('duplicate ' + key); ids.add(key);
  const portions = e.portions.map(p => ({ amount: parseFloat(p.amount), mod: p.mod.trim(), g: parseFloat(p.g) }));

  let density = null, densityNote = null;
  for (const unit of ['fl oz', 'cup', 'tbsp', 'tablespoon', 'tsp']) {
    const p = portions.find(p => p.mod === unit);
    if (p) { density = p.g / (p.amount * volumeML[unit]); densityNote = `${p.amount} ${unit} = ${p.g} g`; break; }
  }
  const pick = (map) => { if (!map[key]) return null; const p = portions.find(p => map[key].test(p.mod)); if (!p) throw new Error(key + ': portion not found'); return { g: p.g / p.amount, label: `${p.amount === 1 ? '1' : p.amount} ${p.mod}` }; };
  const pc = pick(piece), sl = pick(slice);

  const ref = `USDA FoodData Central SR Legacy, FDC ${fdc}: ${e.desc}`;
  entries.push(`        Food(
            id: "usda:${fdc}",
            name: ${swiftString(name)},
            aliases: [${aliases.map(swiftString).join(', ')}],
            state: .${state},
            basis: .per100g,
            per100: Nutrients(energyKcal: ${num(e.nut.kcal)}, protein: ${num(e.nut.protein)}, carbohydrates: ${num(e.nut.carbs)}, fat: ${num(e.nut.fat)}),
            densityGramsPerMl: ${density === null ? 'nil' : num(density)},${densityNote ? ' // ' + densityNote : ''}
            pieceGrams: ${pc ? num(pc.g) : 'nil'},
            pieceLabel: ${pc ? swiftString(pc.label) : 'nil'},
            sliceGrams: ${sl ? num(sl.g) : 'nil'},${sl ? ' // ' + sl.label : ''}
            source: .usda,
            reference: ${swiftString(ref)}
        )`);
}
const out = `// GENERATED FILE — do not edit by hand.
// Source: USDA FoodData Central, SR Legacy (April 2018), public domain.
// Generator: tools/catalog/generate.js (see tools/catalog/README.md).
// Values per 100 g exactly as published (energy 1008, protein 1003,
// carbohydrate by difference 1005, total fat 1004). Densities and unit weights
// come from USDA measured portions, cited next to each value.

enum FoodCatalogData {
    static let foods: [Food] = [
${entries.join(',\n')}
    ]
}
`;
fs.writeFileSync(process.argv[4], out);
console.log('foods:', entries.length);
