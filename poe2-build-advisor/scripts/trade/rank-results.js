'use strict';
// 从可见市集结果整理的本地 JSON 数组，输入顺序为已核实的价格顺序。
const fs = require('node:fs');
const read = path => JSON.parse(fs.readFileSync(path, 'utf8').replace(/^\uFEFF/, ''));
const [source, profile, top, cheap, max] = process.argv.slice(2);
const W = read(profile).weights;
const TOPN = Number(top), CHEAPN = Number(cheap), MAXLOAD = Number(max);
const rows = read(source);
if (!Array.isArray(rows) || !rows.length || !W) throw Error('缺少候选数组或评分权重');
const matched = rows.length;
const items = rows.slice(0, MAXLOAD).map((row,i) => {
  if (!row.name || !Array.isArray(row.mods) || !row.mods.every(m => typeof m === 'string')) throw Error('缺少装备名或词缀数组');
  for (const key of ['ar','ev','es']) if (row[key] != null && !Number.isFinite(row[key])) throw Error('底子防御请填写数字');
  return {...row, priceRank:i+1};
});
const num = s => Number(s);
const rules = [
  [/^\+(\d+) to maximum Life$/, 'life'], [/^(\d+)% increased Movement Speed$/, 'ms'], [/^\+(\d+) to maximum Mana$/, 'mana'],
  [/^\+(\d+) to Spirit$/, 'spirit'],
  [/^\+(\d+) to Strength$/, 'str'], [/^\+(\d+) to Dexterity$/, 'dex'], [/^\+(\d+) to Intelligence$/, 'int'],
  [/^\+(\d+) to all Attributes$/, ['str', 'dex', 'int']], [/^\+(\d+) to Strength and Dexterity$/, ['str', 'dex']],
  [/^\+(\d+) to Strength and Intelligence$/, ['str', 'int']], [/^\+(\d+) to Dexterity and Intelligence$/, ['dex', 'int']],
  [/^\+(\d+)% to (Fire|Cold|Lightning) Resistance$/, 'eleRes'], [/^\+(\d+)% to all Elemental Resistances$/, 'eleRes', 3],
  [/^\+(\d+)% to (Fire|Cold|Lightning) and (Fire|Cold|Lightning) Resistances$/, 'eleRes', 2],
  [/^\+(\d+)% to (Fire|Cold|Lightning) and Chaos Resistances$/, ['eleRes','chaosRes']],
  [/^\+(\d+)% to Chaos Resistance$/, 'chaosRes'], [/^([\d.]+) Life Regeneration per second$/, 'regen'],
  [/^\+(\d+) to Stun Threshold$/, 'stun'], [/^Gain (\d+) Life per enemy killed$/i, 'lifeOnKill'], [/^Gain (\d+) Mana per enemy killed$/i, 'manaOnKill'],
  [/^(\d+)% increased Rarity of Items found$/, 'rarity'], [/^(\d+)% increased Mana Regeneration Rate$/, 'manaRegen'],
  [/^(\d+)% reduced \w+ Duration on you$/, 'ailmentDur'],
  [/^\+(\d+) to Level of all [\w ]*Skills$/, 'skillLevel'],
  [/^Adds (\d+) to (\d+) Physical Damage to Attacks$/, 'addedPhys', 1, true], [/^Adds (\d+) to (\d+) (Fire|Cold|Lightning) [Dd]amage to Attacks$/, 'addedEle', 1, true],
  [/^Adds (\d+) to (\d+) Physical Damage$/, 'addedPhys', 1, true], [/^Adds (\d+) to (\d+) (Fire|Cold|Lightning|Chaos) Damage$/, 'addedEle', 1, true],
  [/^(\d+)% increased Attack Speed$/, 'attackSpeed'], [/^(\d+)% increased Critical Hit Chance$/, 'critChance'],
  [/^(\d+)% increased Critical Damage Bonus$/, 'critDamage'], [/^(\d+)% increased Physical Damage$/, 'physDmg'],
  [/^(\d+)% increased Spell Damage$/, 'spellDamage'], [/^(\d+)% increased Magnitude of Poison you inflict$/, 'poisonMag'],
  [/^Leech ([\d.]+)% of Physical Attack Damage as Mana$/, 'manaLeech'], [/^Leech ([\d.]+)% of Physical Attack Damage as Life$/, 'lifeLeech'],
  [/^\+(\d+) to maximum Energy Shield$/, 'esFlat'], [/^\+(\d+) to Evasion Rating$/, 'evFlat'], [/^\+(\d+) to Armour$/, 'arFlat']
];
items.forEach(it => {
  const v = {}; const other = [];
  const isArmour = it.ar || it.ev || it.es;
  it.mods.forEach(t => {
    if (/^Bonded:/.test(t)) return;  // Bonded 符文词缀只对特定职业生效
    let hit = false;
    for (const [rx, key, mult, avg] of rules) {
      const m = t.match(rx);
      if (!m) continue;
      hit = true;
      // 护甲类装备上的固定护盾/闪避/护甲已经算进底子数值，不重复计分
      if (isArmour && (key === 'esFlat' || key === 'evFlat' || key === 'arFlat')) break;
      const val = (avg ? (num(m[1]) + num(m[2])) / 2 : num(m[1])) * (mult || 1);
      (Array.isArray(key) ? key : [key]).forEach(k => v[k] = (v[k] || 0) + val);
      break;
    }
    if (!hit && !/increased (Armour|Evasion|Energy Shield)/.test(t)) other.push(t);
  });
  v.es = (it.es || 0) + (v.esFlat || 0); v.ev = (it.ev || 0) + (v.evFlat || 0); v.ar = (it.ar || 0) + (v.arFlat || 0);
  delete v.esFlat; delete v.evFlat; delete v.arFlat;
  let score = 0; const parts = [];
  Object.keys(v).forEach(k => { const w = W[k] || 0; const s = v[k] * w; if (s) { score += s; parts.push(k + ' ' + Math.round(v[k] * 10) / 10 + '×' + w + '=' + Math.round(s)); } });
  it.score = Math.round(score); it.parts = parts; it.other = other;
});
// 保留原词缀供逐项核对。评分会合并三种元素抗性，还会略过权重为零的属性。
const brief = i => ({
  name: i.name, base: i.base, req: i.req, mods: i.mods, ar: i.ar, ev: i.ev, es: i.es,
  score: i.score, priceRank: i.priceRank, price: i.price, fee: i.fee, parts: i.parts, unscored: i.other
});
const byScore = items.slice().sort((a, b) => b.score - a.score || a.priceRank - b.priceRank);
const cheapest = items.slice(0, CHEAPN).sort((a, b) => b.score - a.score || a.priceRank - b.priceRank);
const scores = byScore.map(i => i.score);
const pct = p => scores[Math.min(scores.length - 1, Math.floor(scores.length * p))];
console.log(JSON.stringify({
  status: 'DONE', total: items.length, sampleSize: matched, best: scores[0], p10: pct(0.1), median: pct(0.5), worst: scores[scores.length - 1],
  cheapestPrice: items.length ? items[0].price : '', priceAtCheapN: items.length ? items[Math.min(CHEAPN, items.length) - 1].price : '',
  priceLevels: (() => { const L = []; items.forEach(i => { const l = L[L.length - 1]; if (l && l.price === i.price) l.n++; else L.push({ price: i.price, n: 1, fromRank: i.priceRank }); }); return L.slice(0, 12); })(),
  bestAmongCheapest: cheapest.slice(0, 3).map(brief),
  topByScore: byScore.slice(0, TOPN).map(brief)
}));
