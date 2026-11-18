// Tes engine di Node: node test.js
const fs = require('fs'), vm = require('vm');
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(__dirname + '/engine.js', 'utf8') + ';this.E=BrewEngine;', ctx);
const E = ctx.E;
let bad = 0; const fail = (m) => { bad++; console.log('GAGAL', m); };
const list = JSON.parse(E.recipes());
if (list.length !== 24) fail('jumlah resep ' + list.length);
const stepKeys = {}, bandSamples = [], profKeys = {}, topTypes = {};
let n = 0;
for (const r of list) for (const dose of [10, 12, 15, 18, 20, 25, 30]) for (const roast of ['light', 'medium']) for (const st of ['ringan', 'pas', 'kuat']) {
  const ratios = r.kind === 'espresso' ? [null, 1, 2, 3.5] : (r.fixedRatio ? [null] : [null, 13, 18]);
  for (const ratio of ratios) {
    const m = JSON.parse(E.build(r.id, dose, roast, st, ratio)); n++;
    const s = JSON.stringify(m);
    if (m.error) { fail(r.id + ' ' + m.error); continue; }
    if (/NaN|Infinity|undefined|null/.test(s.replace(/"tech":null/g, ''))) { if (/NaN|Infinity|undefined/.test(s)) fail(`${r.id} ${dose} ${roast} ${st} ${ratio}: NaN/undefined`); }
    if (!m.steps.length) fail(r.id + ' tanpa langkah');
    let prevT = -1;
    for (const x of m.steps) { if (x.t < prevT) fail(r.id + ' waktu mundur'); prevT = x.t; for (const k in x) { stepKeys[k] = stepKeys[k] || new Set(); stepKeys[k].add(x[k] === null ? 'null' : typeof x[k]); } }
    if (r.kind === 'filter' && !(m.clicks >= 88 && m.clicks <= 130)) fail(r.id + ' klik ' + m.clicks);
    if (r.kind === 'espresso' && !(m.clicks >= 20 && m.clicks <= 45)) fail(r.id + ' klik ' + m.clicks);
    if (m.bands && m.bands.length && bandSamples.length < 2) bandSamples.push(m.bands);
    for (const k in (m.profile || {})) { profKeys[k] = profKeys[k] || new Set(); profKeys[k].add(Array.isArray(m.profile[k]) ? 'arr' : typeof m.profile[k]); }
    for (const k in m) { topTypes[k] = topTypes[k] || new Set(); topTypes[k].add(m[k] === null ? 'null' : Array.isArray(m[k]) ? 'arr' : typeof m[k]); }
  }
}
// dosis di luar batas harus ditolak
if (!JSON.parse(E.build('classic', 3, 'light', 'pas', null)).error) fail('dosis 3 harus ditolak');
if (!JSON.parse(E.build('nope', 20, 'light', 'pas', null)).error) fail('id salah harus ditolak');
const c = JSON.parse(E.content());
for (const k of ['tech', 'techOrder', 'ratioV60', 'ratioEsp', 'knobs', 'diag', 'habits']) if (!c[k]) fail('konten ' + k);
console.log('model dites:', n);
console.log('step keys:', Object.fromEntries(Object.entries(stepKeys).map(([k, v]) => [k, [...v]])));
console.log('profile keys:', Object.fromEntries(Object.entries(profKeys).map(([k, v]) => [k, [...v]])));
console.log('top:', Object.fromEntries(Object.entries(topTypes).map(([k, v]) => [k, [...v]])));
console.log('bands sample:', JSON.stringify(bandSamples[0]));
// golden fixtures untuk tes port Swift nanti
const golden = [];
for (const r of list) for (const dose of [18, 20]) for (const roast of ['light', 'medium']) golden.push({ id: r.id, dose, roast, strength: 'pas', ratio: null, model: JSON.parse(E.build(r.id, dose, roast, 'pas', null)) });
fs.writeFileSync(__dirname + '/golden.json', JSON.stringify(golden));
console.log(bad ? bad + ' GAGAL' : 'SEMUA LOLOS');
if (bad) process.exit(1);

// ---- Tes kontrak: bentuk JSON yang diharapkan model Swift (Engine/Models.swift) ----
(function contract() {
  let bad2 = 0; const f = (m) => { bad2++; console.log('KONTRAK GAGAL', m); };
  const isStr = (x) => typeof x === 'string', isNum = (x) => typeof x === 'number' && isFinite(x);
  const rated = (x) => Array.isArray(x) && x.length === 2 && isNum(x[0]) && isStr(x[1]);
  const pairs = (a) => Array.isArray(a) && a.every((p) => Array.isArray(p) && p.length === 2 && isStr(p[0]) && isStr(p[1]));
  for (const r of list) {
    if (!isStr(r.id) || !isStr(r.name) || !isStr(r.group) || !isStr(r.kind) || !isStr(r.dripper)) f('summary ' + r.id);
    if (!isNum(r.baseRatio)) f('baseRatio hilang: ' + r.id);
    for (const roast of ['light', 'medium']) {
      const m = JSON.parse(E.build(r.id, 20, roast, 'pas', null));
      for (const k of ['id', 'name', 'group', 'dripper', 'mode', 'tagline', 'finishText', 'about', 'best', 'hypo', 'compare']) if (!isStr(m[k])) f(r.id + ' ' + k + ' bukan string');
      for (const k of ['temp', 'hot', 'finish', 'clicks']) if (!isNum(m[k])) f(r.id + ' ' + k + ' bukan angka');
      if (typeof m.exp !== 'boolean') f(r.id + ' exp');
      for (const k of ['prep', 'flavor', 'why', 'watch']) if (!Array.isArray(m[k]) || !m[k].every(isStr)) f(r.id + ' ' + k);
      if (!pairs(m.extraDial) || !pairs(m.dialin)) f(r.id + ' dialin/extraDial');
      if (!m.profile || !isStr(m.profile.purpose) || !['body', 'acid', 'sweet', 'clear'].every((k) => rated(m.profile[k]))) f(r.id + ' profile');
      for (const s of m.steps) {
        if (!['pour', 'action', 'wait'].includes(s.kind) || !isNum(s.t) || !isStr(s.title) || !isStr(s.note)) f(r.id + ' step dasar');
        for (const k of ['to', 'dur', 'amt', 'temp']) if (s[k] !== undefined && !isNum(s[k])) f(r.id + ' step.' + k);
        if (s.sw !== undefined && !isStr(s.sw)) f(r.id + ' step.sw');
        if (s.tech !== undefined && s.tech !== null && !isStr(s.tech)) f(r.id + ' step.tech');
      }
      for (const s of m.specs) if (!isStr(s.k) || !isStr(s.v) || (s.u !== undefined && !isStr(s.u))) f(r.id + ' spec');
      for (const b of m.bands) if (!isNum(b.from) || !isNum(b.to) || !isStr(b.label)) f(r.id + ' band');
    }
  }
  for (const k of ['v60', 'esp']) {
    if (!Array.isArray(c.knobs[k]) || !c.knobs[k].every((x) => isStr(x.k) && Array.isArray(x.a) && x.a.length >= 2 && Array.isArray(x.b) && x.b.length >= 2 && isStr(x.tip))) f('knobs ' + k);
    if (!Array.isArray(c.diag[k]) || !c.diag[k].every((x) => isStr(x.id) && isStr(x.label) && isStr(x.diag) && Array.isArray(x.causes) && Array.isArray(x.fixes))) f('diag ' + k);
    if (!Array.isArray(c.habits[k]) || !c.habits[k].every(isStr)) f('habits ' + k);
  }
  for (const k of ['ratioV60', 'ratioEsp']) if (!c[k].every((x) => isNum(x.r) && isStr(x.name) && isStr(x.d) && (x.use === undefined || isStr(x.use)))) f(k);
  for (const k of c.techOrder) if (!c.tech[k] || !isStr(c.tech[k].name) || !isStr(c.tech[k].how)) f('tech ' + k);
  console.log(bad2 ? bad2 + ' KONTRAK GAGAL' : 'KONTRAK JSON OK');
  if (bad2) process.exit(1);
})();
