// node dump.js <dataDir> <selection.json>: prints nutrients + portions for review
const fs=require('fs'),path=require('path');const dir=process.argv[2];
function parseCSV(t){const r=[];let row=[],f='',q=false;for(let i=0;i<t.length;i++){const c=t[i];if(q){if(c==='"'){if(t[i+1]==='"'){f+='"';i++}else q=false}else f+=c}else if(c==='"')q=true;else if(c===','){row.push(f);f=''}else if(c==='\n'){row.push(f);r.push(row);row=[];f=''}else if(c!=='\r')f+=c}if(f||row.length){row.push(f);r.push(row)}return r}
const sel=JSON.parse(fs.readFileSync(process.argv[3],'utf8')).filter(s=>s[2]!=='-');const ids=new Set(sel.map(s=>s[0]));
const foods={};for(const r of parseCSV(fs.readFileSync(path.join(dir,'food.csv'),'utf8')).slice(1))if(ids.has(r[0]))foods[r[0]]=r[2];
const units={};for(const r of parseCSV(fs.readFileSync(path.join(dir,'measure_unit.csv'),'utf8')).slice(1))units[r[0]]=r[1];
const nut={};const want={'1008':'kcal','1003':'protein','1005':'carbs','1004':'fat'};
const lines=fs.readFileSync(path.join(dir,'food_nutrient.csv'),'utf8').split('\n');
for(const l of lines){const p=l.split('","');if(p.length<4)continue;const fdc=p[1],n=p[2];if(ids.has(fdc)&&want[n]){(nut[fdc]=nut[fdc]||{})[want[n]]=parseFloat(p[3])}}
const por={};for(const r of parseCSV(fs.readFileSync(path.join(dir,'food_portion.csv'),'utf8')).slice(1))if(ids.has(r[1]))(por[r[1]]=por[r[1]]||[]).push({amount:r[3],unit:units[r[4]]||r[4],desc:r[5],mod:r[6],g:r[7]});
const out={};for(const s of sel){out[s[0]]={desc:foods[s[0]],nut:nut[s[0]],portions:por[s[0]]||[]};}
fs.writeFileSync('usda_extract.json',JSON.stringify(out,null,1));
for(const s of sel){const o=out[s[0]];console.log(s[1]+' | '+o.desc+' | '+JSON.stringify(o.nut));for(const p of o.portions)console.log('     '+p.amount+' '+p.unit+' '+p.desc+' '+p.mod+' = '+p.g+' g');}
