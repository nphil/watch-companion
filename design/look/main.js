// Today with its real sizes, and a tray to change clock and theme.
// Address options for checks: ?f=<face>  ?t=<theme>  ?at=<minute of the day>  ?tray=0  ?hold=1 (hands folded)
import { themes, theme as themeOf, mix, contrast } from './themes.mjs';
import { faces, face as faceOf } from './faces.js';
import { motif } from './motifs.js';
import { Dial, MEASURES, still } from './dial.js';
import { ic } from '../mock/js/icons.js';
import * as D from '../mock/js/data.js';

const $ = (id) => document.getElementById(id); const root = document.documentElement; const q = new URLSearchParams(location.search); const alpha = (h, a) => `${h}${Math.round(a * 255).toString(16).padStart(2, '0')}`;
let face = faceOf(q.get('f')) ?? faces[0]; let theme = themeOf(q.get('t')) ?? themeOf('dawn'); let tab = q.get('tab') ?? 'clock'; let measure = MEASURES[0]; let dial; let place;

function colours() {
  const t = theme; const set = { ground: t.ground, panel: t.panel, raised: t.raised, well: t.well, ink: t.ink, ink2: t.ink2, ink3: t.ink3, accent: t.accent, accentInk: t.accentInk, spark: t.spark, sparkInk: contrast('#FFFFFF', t.spark) > 4 ? '#FFFFFF' : mix('#000000', t.ground, 0.2), measure: t[measure.key], edge: alpha(t.line, t.isDark ? 0.09 : 0.1), hair: alpha(t.line, t.isDark ? 0.085 : 0.11), g1: alpha(t.glows[0], t.lift), g2: alpha(t.glows[1], t.lift), glass: alpha(t.panel, 0.92), shade: t.isDark ? 'rgb(0 0 0/.34)' : alpha(t.ink, 0.13) };
  for (const [k, v] of Object.entries(set)) root.style.setProperty(`--${k}`, v); root.style.colorScheme = t.isDark ? 'dark' : 'light';
}
function layout() {
  const wide = innerWidth >= 860; root.classList.toggle('wide', wide); const w = $('phone').clientWidth; const h = $('phone').clientHeight; const tray = wide || q.get('tray') === '0' ? 0 : $('tray').offsetHeight; $('tray').hidden = q.get('tray') === '0';
  // the round window stands at the clock's shoulder, 8 clear of it, and the clock stays whole
  const v = 42; const S = Math.round(Math.min(w - 56, h - tray - 124, 352)); const R = S / 2; const dx = Math.min(w / 2 - 16 - v, (R + v + 8) * 0.8); const dy = Math.sqrt((R + v + 8) ** 2 - dx ** 2); const cy = Math.max(R + 58, dy + v + 14);
  place = { w, h, S, x: w / 2, y: cy, r: R }; Object.assign($('dial').style, { left: `${w / 2 - R}px`, top: `${cy - R}px` }); Object.assign($('value').style, { width: `${v * 2}px`, height: `${v * 2}px`, left: `${w / 2 + dx - v}px`, top: `${cy - dy - v}px` }); $('measures').style.top = `${cy + R + 14}px`; $('sheet').style.top = `${cy + R + 14 + 46 + 16}px`;
}
function backdrop() { motif($('motif'), place.w, Math.min(place.h, place.y + place.r + 96), place, theme); $('motif').style.width = `${place.w}px`; $('motif').style.height = `${Math.min(place.h, place.y + place.r + 96)}px`; }
function sheet() { const t = theme; const cv = (id, w, h) => { const c = $(id); const r = Math.min(3, devicePixelRatio || 1); c.width = w * r; c.height = h * r; c.style.width = `${w}px`; c.style.height = `${h}px`; const g = c.getContext('2d'); g.scale(r, r); return g; }; const w = place.w - 40;
  let g = cv('night', w, 30); const n = D.NIGHTS.at(-1); const ink = [t.awake, t.light, t.dreaming, t.deep]; const f = g.createLinearGradient(0, 0, w, 0); n.stages.forEach((s) => f.addColorStop((((s.a + s.b) / 2) - n.a) / (n.b - n.a), ink[s.stage])); g.fillStyle = f; g.beginPath(); g.roundRect(0, 8, w, 12, 6); g.fill();
  g = cv('steps', w, 54); const day = 6 * D.DAY; for (let i = 0; i < 24; i++) { const a = D.idx(day + i * 60); const b = D.idx(Math.min(D.NOW, day + i * 60 + 55)); const s = day + i * 60 < D.NOW ? Math.max(0, D.S.steps[b] - D.S.steps[a]) : 0; const tall = Math.sqrt(s / 5200) * 48; g.fillStyle = s > 20 ? t.accent : alpha(t.line, t.isDark ? 0.16 : 0.22); g.beginPath(); g.roundRect(i * w / 24 + 1.5, 52 - Math.max(3, tall), w / 24 - 3, Math.max(3, tall), 3.5); g.fill(); } }
function words(x, live) { const i = D.idx(x); $('value').firstElementChild.textContent = measure.say(i); $('value').lastElementChild.textContent = measure.unit; const d = Math.floor(x / D.DAY); $('day').textContent = `${D.dayName(d)}, Dec ${D.DAYS[d]?.n ?? 16 + d}`; $('now').classList.toggle('on', !live); }
function list() {
  const box = $('list'); box.textContent = ''; for (const b of $('seg').children) b.setAttribute('aria-selected', b.dataset.k === tab);
  const tile = (id, name, on, paint) => { const b = document.createElement('button'); b.className = 'tile'; b.dataset.id = id; b.setAttribute('aria-pressed', on); b.innerHTML = '<div class="pic"></div>'; b.append(name); const p = b.firstElementChild; paint(p); box.append(b); return b; };
  const back = (p, t, S = 98) => { p.style.background = `radial-gradient(120% 90% at 0 0,${alpha(t.glows[0], t.lift)},transparent 74%),radial-gradient(110% 90% at 100% 60%,${alpha(t.glows[1], t.lift)},transparent 76%),${t.ground}`; const c = document.createElement('canvas'); motif(c, S * 2.6, 104 * 2.6, { x: S * 1.3, y: 135, r: 104 }, t, 1.2); p.append(c); };
  if (tab === 'clock') for (const f of faces) tile(f.id, f.name, f === face, (p) => { back(p, theme); p.append(still(84, f, theme)); });
  else for (const t of themes.filter((x) => x.isDark === (tab === 'dark'))) tile(t.id, t.name, t === theme, (p) => { back(p, t); p.append(still(80, face.wheel ? faces[0] : face, t)); });
  box.querySelector('[aria-pressed=true]')?.scrollIntoView({ block: 'nearest', inline: 'center' });
}
function dress() { colours(); layout(); backdrop(); sheet(); dial.look(face, theme); }

$('measures').innerHTML = MEASURES.map((m, i) => `<button role="tab" data-k="${i}" aria-selected="${!i}">${ic(m.icon)}<span>${m.name}</span></button>`).join(''); $('tabs').innerHTML = [['clock', 'Today'], ['route', 'Activities'], ['layout-grid', 'Apps'], ['watch', 'Watch']].map(([i, n]) => `<span>${ic(i)}${n}</span>`).join('');
const tint = () => document.querySelectorAll('#measures .ic').forEach((e, i) => { e.style.color = theme[MEASURES[i].key]; });
const pick = (i) => { measure = MEASURES[i]; for (const b of $('measures').children) b.setAttribute('aria-selected', +b.dataset.k === i); colours(); dial.show(measure); };
$('measures').addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) pick(+b.dataset.k); }); $('value').addEventListener('click', () => pick((MEASURES.indexOf(measure) + 1) % 3)); $('now').addEventListener('click', () => dial.now());
$('seg').addEventListener('click', (e) => { const b = e.target.closest('button'); if (!b || b.dataset.k === tab) return; tab = b.dataset.k; list(); });
$('list').addEventListener('click', (e) => { const b = e.target.closest('.tile'); if (!b) return; if (tab === 'clock') face = faceOf(b.dataset.id); else { theme = themeOf(b.dataset.id); tint(); } for (const x of $('list').children) x.setAttribute('aria-pressed', x === b); dress(); });
addEventListener('resize', () => { const was = place.S; layout(); if (place.S !== was) location.reload(); else backdrop(); });

await Promise.all(['atelier', 'studio', 'field', 'roma', 'deco', 'pop', 'disco'].map((n) => document.fonts.load(`20px n-${n}`, '12XI')).concat([document.fonts.load('600 30px Manrope'), document.fonts.load('600 15px Inter')]));
colours(); list(); layout(); dial = new Dial($('dial'), place.S, { onMoment: words }); tint(); dress(); if (q.get('m')) pick(+q.get('m'));
if (q.get('at')) { dial.time.t = 6 * D.DAY + +q.get('at'); dial.frame(dial.time.t); } if (q.get('hold')) { dial.folding.set(1); }
globalThis.sample = { dial, themes, faces, use(f, t) { if (f) face = faceOf(f); if (t) theme = themeOf(t); tint(); dress(); list(); } }; root.dataset.ready = '1';
