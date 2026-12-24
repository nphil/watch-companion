// Today: the day is a ring. The finger turns it under a fixed mark at the top. The small round window at the upper right,
// the watch's own signature, shows the one value being looked at and hides the place where yesterday meets tomorrow.
//
// The ring is a disc with the 24 hours painted on it, in 16 pieces of an hour and a half. Turning only rotates the disc.
// A piece is painted again (with the next or the previous day) at the one moment it is out of sight behind the window.
import { h, ic, Spring, drag, clamp, put, page, syncMark, buzz } from './ui.js';
import * as D from './data.js';
import { now, has, night, nights } from './state.js';
import { range, hours } from './art.js';
import { line, tints, tintAt } from './night.js';
import { can } from './watches.js';
import { sleepPage } from './sleep.js';
import { trainingPage } from './activities.js';

const TAU = Math.PI * 2; const PIECE = 90; const PIECES = 16; const BIN = 10;
// What the bars can show, in order of worth. The first three the watch knows get a button. `bar` is how far a bar grows at sample i, `say` what the window reads.
const ALL = [{ key: 'heart', name: 'Heart', icon: 'heart', unit: 'bpm', bar: (i) => clamp((D.S.hr[i] - 40) / 125, 0.02, 1), say: (i) => Math.round(D.S.hr[i]) }, { key: 'energy', name: 'Energy', icon: 'zap', unit: 'energy', bar: (i) => D.S.en[i] / 100, say: (i) => Math.round(D.S.en[i]) },
  { key: 'stress', name: 'Stress', icon: 'wind', unit: 'stress', bar: (i) => D.S.st[i] / 100, say: (i) => Math.round(D.S.st[i]) }, { key: 'steps', name: 'Steps', icon: 'footprints', unit: 'steps', bar: (i) => Math.sqrt(clamp((D.S.steps[Math.min(D.N - 1, i + 1)] - D.S.steps[i]) / 480, 0, 1)), say: (i) => D.num(D.S.steps[i]) }];
// All radii, from the outside in. S is the ring's size on the screen.
function geometry(S) { const R = S / 2; const out = R - 4; const deep = R * 0.21; const inn = out - deep; const band = inn - 12; const sun = band - 8; return { R, out, deep, inn, band, sun, label: sun - 6, win: S * 0.175, winAt: R + 6 - S * 0.175 }; }

const xy = (t, r) => { const a = t / D.DAY * TAU; return `${(Math.sin(a) * r).toFixed(2)} ${(-Math.cos(a) * r).toFixed(2)}`; };
const spoke = (t, a, b) => `M${xy(t, a)}L${xy(t, b)}`; const bow = (a, b, r) => `M${xy(a, r)}A${r} ${r} 0 0 1 ${xy(b, r)}`;
const WIDE = 9; const seen = new Map(); const COLOURS = (n) => seen.get(n) ?? seen.set(n, tints(n, 14, 15)).get(n); // being awake shows on the ring from a quarter of an hour
const steady = (g, t0, layer, grow) => { let d = ''; for (let q = t0; q < t0 + PIECE; q += BIN) if (has(q)) d += spoke(q, g.inn, g.inn + 2 + layer.bar(D.idx(q)) * (g.deep - 4) * grow); return d; };
function piece(g, t0, layer) { // an hour and a half of the ring
  const t1 = t0 + PIECE; let none = ''; for (let q = t0; q < t1; q += BIN) if (!has(q)) none += spoke(q, g.inn, g.inn + 1.5);
  const cap = WIDE / 2 * D.DAY / TAU / g.band; const at = (t) => xy(t, g.band).split(' '); let dark = ''; let act = ''; let ends = ''; // round ends stay inside their own time, so two arcs never touch
  const cut = (e) => { const c = Math.min(cap, (e.b - e.a) / 2); return { from: e.a + c, to: e.b - c }; }; const show = ({ from, to }, arc, dot) => { const a = Math.max(from, t0); const b = Math.min(to, t1); if (b > a) arc(bow(a, b + (to > t1 ? 1 : 0), g.band)); for (const x of [from, to]) if (x >= t0 && x < t1) dot(x, `M${xy(x, g.band)}h0`); };
  for (const n of nights()) if (n.b > t0 && n.a < t1) { const list = COLOURS(n); const id = `n-${(t0 + 7 * D.DAY) % D.DAY}`; const [[x1, y1], [x2, y2]] = [at(t0), at(t1)];
    const run = () => `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}">${Array.from({ length: 19 }, (_, i) => `<stop offset="${(i / 18).toFixed(3)}" stop-color="${tintAt(list, t0 + i * 5)}"/>`).join('')}</linearGradient>`;
    show(cut(n), (d) => { dark += `${run()}<path class="rs" stroke="url(#${id})" d="${d}"/>`; }, (x, d) => { dark += `<path class="rs re2" stroke="${tintAt(list, x)}" d="${d}"/>`; }); }
  for (const e of D.ACTS) show(cut(e), (d) => { act += d; }, (_, d) => { ends += d; });
  const d0 = Math.floor(t0 / D.DAY) * D.DAY; const a = Math.max(d0 + D.RISE, t0); const b = Math.min(d0 + D.SET, t1);
  return `<path class="rb" d="${steady(g, t0, layer, 1)}"/><path class="rn" d="${none}"/>${dark}${act ? `<path class="ra" d="${act}"/>` : ''}${ends ? `<path class="ra re2" d="${ends}"/>` : ''}${b > a ? `<path class="rd" d="${bow(a, b, g.sun)}"/>` : ''}`;
}

export function today(app) {
  const W = app.screen.clientWidth; const HH = app.screen.clientHeight; const S = Math.round(Math.min(W - 24, HH * 0.48)); const g = geometry(S); const { R } = g; const away = now.id === 'away'; const LAYERS = ALL.filter((l) => l.key === 'heart' || l.key === 'steps' || can(l.key)).slice(0, 3);
  const signs = [...nights().map((n) => ({ t: (n.a + n.b) / 2, icon: 'moon' })), ...D.ACTS.map((e) => ({ t: (e.a + e.b) / 2, icon: e.icon, small: e.b - e.a < 90 }))].filter((s) => !s.small && has(s.t));
  const p = h(`<section class="page dial" aria-label="Today"><header class="today-h"><span class="day"></span><i class="sync-g">${syncMark}</i>${away ? `<i class="far-g" role="img" aria-label="Watch out of reach">${ic('watch-off')}</i>` : ''}<button class="nowb tap" tabindex="-1"><span>${away ? 'Latest' : 'Now'}</span></button></header>
    <div class="ring" data-x data-y style="width:${S}px;height:${S}px" role="slider" tabindex="0" aria-label="Your day" aria-valuemin="0" aria-valuemax="${D.NOW}">
      <div class="disc"><svg viewBox="${-R} ${-R} ${S} ${S}" width="${S}" height="${S}" aria-hidden="true" style="--bar:${Math.max(2.6, g.out * TAU / 144 * 0.52).toFixed(2)}px">${'<g></g>'.repeat(PIECES)}</svg></div>
      ${Array.from({ length: 8 }, (_, i) => `<span class="hour" aria-hidden="true">${D.clock(i * 180).replace(':00', '')}</span>`).join('')}
      ${signs.map((s) => `<i class="sign" aria-hidden="true">${ic(s.icon)}</i>`).join('')}
      <i class="mark"></i><div class="at"><b class="ct"><span></span><small></small></b><span class="cs"></span></div><button class="value tap"><b></b><span></span></button></div>
    <div class="layers" role="tablist">${LAYERS.map((l, i) => `<button role="tab" class="tap" data-k="${i}" data-c="${l.key}" aria-selected="${!i}">${ic(l.icon, 'm')}<span>${l.name}</span></button>`).join('')}</div>
    <section class="rest" aria-label="The rest of the day"><i class="grab"></i><div class="rest-b"></div></section></section>`);
  const $ = (s) => p.querySelector(s); const time = app.time; const ring = $('.ring'); const disc = $('.disc'); const bits = [...p.querySelectorAll('.disc g')]; let layer = 0;
  if (!has(time.max)) time.max = now.last; time.min = Math.max(40, now.first); if (time.t > time.max) time.t = time.max;

  // ---- the ring ----
  const paint = (i, day) => { bits[i].day = day; bits[i].innerHTML = piece(g, day * D.DAY + i * PIECE, LAYERS[layer]); };
  const again = () => bits.forEach((_, i) => paint(i, bits[i].day)); const names = [...p.querySelectorAll('.hour')]; let half = []; let turn = NaN;
  function frame(t) {
    disc.style.transform = `rotate(${(-t / D.DAY * 360).toFixed(3)}deg)`;
    const k = Math.floor((t + 180 - PIECE / 2) / PIECE); if (k !== turn) { turn = k; for (let i = 0; i < PIECES; i++) { const day = Math.floor((t + 180 - (i + 0.5) * PIECE) / D.DAY); if (bits[i].day !== day) paint(i, day); } }
    for (let i = 0; i < 8; i++) { const n = names[i]; if (n.off || !half.length) continue; const a = ((i * 180 - t) / D.DAY * TAU) % TAU; const s = Math.sin(a); const c = Math.cos(a); const [w, hh] = half[i]; const r = g.label - Math.abs(s) * w - Math.abs(c) * hh; const x = s * r; const y = -c * r;
      const on = (c < 0 || Math.abs(x) > w + 10) && Math.hypot(x - g.winAt, y + g.winAt) > g.win + 14 + Math.max(w, hh); // clear of the mark and of the round window, or gone
      n.style.transform = `translate3d(${(R + x - w).toFixed(1)}px,${(R + y - hh).toFixed(1)}px,0)`; if (n.on !== on) { n.on = on; n.classList.toggle('on', on); } }
  }
  const marks = [...p.querySelectorAll('.sign')]; const ride = (t) => marks.forEach((n, i) => { // the moon on a night, the mountain on a hike
    const dt = signs[i].t - t; const a = dt / D.DAY * TAU; const x = Math.sin(a) * g.band; const y = -Math.cos(a) * g.band; const on = dt > -1240 && dt < 160 && Math.abs(x) > 13 | y > 0 && Math.hypot(x - g.winAt, y + g.winAt) > g.win + 22; if (on) n.style.transform = `translate3d(${(R + x - 11).toFixed(1)}px,${(R + y - 11).toFixed(1)}px,0)`; if (n.on !== !!on) { n.on = !!on; n.classList.toggle('on', n.on); } });
  const measure = () => { half = names.map((n) => [n.offsetWidth / 2, n.offsetHeight / 2]); names.forEach((n, i) => { n.off = app.ts > 1.4 && i % 2 === 1; n.hidden = n.off; }); };

  // ---- the words ----
  const ct = $('.ct span'); const ap = $('.ct small'); const cs = $('.cs'); const val = $('.value b'); const unit = $('.value span'); const nowb = $('.nowb'); let li = -1; let lm = ''; let ld = -1; let lh = -1;
  let sun = false; const said = (x) => (sun && has(x) ? 'Daylight' : told(x)); const told = (x) => (!has(x) ? 'Not worn' : !time.live ? D.moment(x) : away ? '2 hours ago' : now.id === 'syncing' ? 'Syncing' : D.moment(x));
  function words(t, i) {
    const x = clamp(t, time.min, time.max); const { live } = time; const known = has(x); const L = LAYERS[layer]; const [a, b] = D.clock(live ? time.max : Math.round(x / 5) * 5).split(' '); put(ct, a); put(ap, b); put(cs, said(x));
    if (known) { if (val.icon) { val.icon = false; val.__t = null; } const s = String(L.say(i)); if (s.length > 3 !== val.long) { val.long = s.length > 3; val.parentElement.classList.toggle('long', val.long); } put(val, s); put(unit, L.unit); } else if (!val.icon) { val.icon = true; val.innerHTML = ic('watch-off'); put(unit, ''); }
    if (live !== lm) { lm = live; nowb.classList.toggle('on', !live); nowb.tabIndex = live ? -1 : 0; } const d = Math.floor(x / D.DAY); if (d !== ld) { ld = d; put($('.day'), `${d > 4 ? D.dayName(d) : D.DAYS[d].long}, Dec ${D.DAYS[d].n}`); } const hr = Math.floor(x / 60); if (hr !== lh) { if (lh >= 0) buzz(); lh = hr; }
    clearTimeout(words.t); words.t = setTimeout(() => { ring.setAttribute('aria-valuenow', Math.round(x)); ring.setAttribute('aria-valuetext', `${$('.day').textContent}, ${D.clock(x)}${said(x) ? `, ${said(x).toLowerCase()}` : ''}${known ? `, ${L.name.toLowerCase()} ${val.textContent}` : ''}`); below(x); }, 90);
  }
  time.on((t, i) => { if (!p.isConnected) return; frame(t); ride(t); if (i !== li || time.live !== lm) { li = i; words(t, i); } });

  // ---- the finger ----
  const angle = (x, y) => { const r = ring.getBoundingClientRect(); return Math.atan2(y - r.top - r.height / 2, x - r.left - r.width / 2); }; let a0 = 0; let sum = 0; let hist = [];
  drag(ring, { axis: 'xy', slop: 5, when: (e) => !e.target.closest('.value'), start: ({ e }) => { time.hold(); a0 = angle(e.clientX, e.clientY); sum = 0; hist = []; return true; },
    move: ({ x, y }) => { const a = angle(x, y); let d = a - a0; if (d > Math.PI) d -= TAU; if (d < -Math.PI) d += TAU; a0 = a; sum += d; hist.push([performance.now(), sum]); if (hist.length > 8) hist.shift(); time.by(-sum / TAU * D.DAY); },
    end: () => { const n = performance.now(); const q = hist.filter((z) => n - z[0] < 70); const v = q.length > 1 ? (q.at(-1)[1] - q[0][1]) / Math.max(8, q.at(-1)[0] - q[0][0]) : 0; time.release(-v / TAU * D.DAY); },
    tap: ({ x, y }) => { const r = ring.getBoundingClientRect(); const far = Math.hypot(x - r.left - R, y - r.top - R); if (far < g.label - 30) return; let w = angle(x, y) + Math.PI / 2; if (w > TAU / 8) w -= TAU; const to = Math.round((time.t + w / TAU * D.DAY) / 5) * 5; time.glide(to); const m = to % D.DAY; if (far < g.inn && has(to) && !D.moment(to) && m > D.RISE && m < D.SET) { sun = true; clearTimeout(p.sun); p.sun = setTimeout(() => { sun = false; words(time.t, D.idx(clamp(time.t, time.min, time.max))); }, 2200); } } });
  ring.addEventListener('pointerdown', () => { if (time.raf || time.sp.raf) time.hold(); }); nowb.addEventListener('click', () => { buzz(); time.now(); });
  ring.addEventListener('keydown', (e) => { const s = { ArrowLeft: -30, ArrowDown: -30, ArrowRight: 30, ArrowUp: 30, PageDown: -D.DAY, PageUp: D.DAY }[e.key]; if (s) { e.preventDefault(); time.set(Math.round((time.t + s) / 5) * 5); } if (e.key === 'End') time.now(); });

  // ---- another measure: the bars grow into their new shape ----
  const gs = new Spring((x) => bits.forEach((b, i) => { const k = b.firstElementChild; if (k) k.setAttribute('d', steady(g, b.day * D.DAY + i * PIECE, LAYERS[layer], x)); }), 1, 380); gs.eps = 0.004; const value = $('.value');
  const label = () => value.setAttribute('aria-label', `Showing ${LAYERS[layer].name.toLowerCase()}. Show ${LAYERS[(layer + 1) % LAYERS.length].name.toLowerCase()}`);
  const pick = (n) => { layer = n; p.querySelectorAll('.layers button').forEach((b, q) => b.setAttribute('aria-selected', q === n)); ring.dataset.l = LAYERS[n].key; gs.x = 0.15; gs.v = 0; gs.go(1); buzz(); label(); words(time.t, D.idx(clamp(time.t, time.min, time.max))); };
  ring.dataset.l = LAYERS[0].key; label(); value.addEventListener('click', () => pick((layer + 1) % LAYERS.length)); $('.layers').addEventListener('click', (e) => { const b = e.target.closest('button'); if (b && +b.dataset.k !== layer) pick(+b.dataset.k); });

  // ---- the rest of the day, pulled up from below ----
  const pu = $('.rest'); const box = $('.rest-b'); let open = false; let shut = 0; const top = () => app.top + 56; let y0 = 0;
  const sp = new Spring((y) => { pu.style.transform = `translate3d(0,${y}px,0)`; const f = clamp(1 - (y - top()) / Math.max(1, shut - top()), 0, 1); ring.style.opacity = 1 - f; ring.style.transform = f ? `scale(${1 - f * 0.08})` : ''; }, 0, 380);
  const set = (o, v) => { open = o; box.classList.toggle('open', o); if (!o) box.scrollTop = 0; ring.inert = p.querySelector('.layers').inert = o; sp.go(o ? top() : shut, { v }); }; p.lift = () => { set(true); sp.set(top()); };
  drag(pu, { axis: 'y', start: ({ dy }) => { if (open && (box.scrollTop > 0 || dy < 0)) return false; sp.stop(); y0 = sp.x; return true; }, move: ({ dy }) => { const lo = top(); let y = y0 + dy; if (y < lo) y = lo - (lo - y) * 0.2; if (y > shut) y = shut + (y - shut) * 0.25; sp.x = y; sp.v = 0; sp.paint(y); }, end: ({ vy }) => set(vy < -0.35 ? true : vy > 0.35 ? false : sp.x < (shut + top()) / 2, vy), tap: ({ e }) => { if (!e.target.closest('button')) set(!open); } });
  const steps = '<div class="rr steps"><span class="ph2"><h2>Steps</h2><b class="stp"></b></span><div class="hb"></div><p class="inl">' + `${can('floors') ? `<span>${ic('trending-up', 'm')}<b class="fl"></b> floors</span>` : ''}<span>${ic('flame', 'm')}<b class="cl"></b> cal</span></p></div>`;
  const slept = (n) => (n ? `<button class="rr" data-go="sleep"><span class="ph2"><h2>Sleep</h2><b>${D.dur(n.asleep)}</b>${ic('chevron-right')}</span>${line(n, W - 40, 64)}</button>` : `<button class="rr" data-go="sleep"><span class="ph2 bare"><h2>Sleep</h2><b>Not worn</b>${ic('chevron-right')}</span></button>`);
  const body = `<div class="rr"><h2>Vitals</h2>${D.BODY.filter((b) => b.id === 'rest' || can(b.can)).map((b) => `<div class="br"><span>${b.name}</span>${range(b)}<b>${b.v}<small> ${b.unit}</small></b></div>`).join('')}</div>`;
  const train = !can('load') ? '' : `<button class="rr" data-go="training"><span class="ph2 bare"><h2>Recovery</h2><b>${D.TRAIN.recover} h</b>${ic('chevron-right')}</span></button>`;
  let ud = -1; function below(x) {
    const d = Math.min(6, Math.floor(x / D.DAY)); const i = D.idx(x); const fresh = now.id === 'fresh'; const from = fresh ? D.idx(now.first) : -1; const since = (a) => D.num(a[i] - (from < 0 ? 0 : a[from]));
    if (d !== ud) { ud = d; p.night = night(d); box.innerHTML = fresh ? steps : slept(p.night) + steps + (d === 6 ? (p.night ? body : '') + train : ''); }
    const some = since(D.S.steps); box.querySelector('.steps').classList.toggle('zero', some === '0'); put(box.querySelector('.stp'), some); if (can('floors')) put(box.querySelector('.fl'), since(D.S.floors)); put(box.querySelector('.cl'), since(D.S.cal)); if (!fresh) box.querySelector('.hb').innerHTML = hours(d, W - 40, 52, x);
  }
  p.addEventListener('click', (e) => { const go = e.target.closest('[data-go]')?.dataset.go; if (go === 'sleep') app.push(sleepPage(app, ud)); if (go === 'training') app.push(trainingPage()); });

  // the last stretch arrives while he watches: the ring turns itself up to now, unless a finger has it
  p.arrive = () => { const follow = time.live; now.last = time.max = D.NOW; now.id = ''; again(); app.screen.classList.remove('syncing'); app.stacks.watch?.pages[0].refresh(); if (follow) time.now(); else { li = -1; words(time.t, D.idx(time.t)); } };
  p.mounted = () => { const lay = $('.layers'); lay.style.top = `${app.top + 78 + S}px`; shut = lay.offsetTop + lay.offsetHeight + 16; box.style.height = `${HH - top() - 24}px`; measure(); sp.set(shut); frame(time.t); ride(time.t); words(time.t, D.idx(time.t)); below(clamp(time.t, time.min, time.max)); };
  p.again = () => (open ? set(false) : time.now()); return p;
}
