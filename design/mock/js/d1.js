// Direction 1, "Landscape": the day is a view. Energy is the far ridge, the heart is the near one, and the sun or
// moon stands where it stood. The finger slides the whole view; a fixed line marks the moment being looked at.
import { h, ic, App, Spring, drag, clamp, put, page, scroller, pullToSync, syncMark, seg, bindSeg, swap, buzz, freeze } from './ui.js';
import * as D from './data.js';
import { Time } from './time.js';
import { css, path, hypno, range, hours, map, profile, hike } from './art.js';
import { sleepPage, appsPage, appPage, sourcePage, watchPage, alarmsPage, facePage, connectionsPage, pairing, trainingBody, openByName } from './pages.js';

const PPM = 28 / 60; const DW = D.DAY * PPM; const GROUND = 40; const LABEL = 26;

function today(app) {
  const W = app.screen.clientWidth; const p = h(`<section class="page today" aria-label="Today"><div class="scroll"><div class="lift">
    <div class="hero" data-x><div class="sky"><i class="n"></i><i class="u"></i><i class="d"></i></div>
      <div class="moment"><h1><span class="m1"></span><span class="m2"></span></h1><button class="nowb tap" tabindex="-1"><span>Now</span>${ic('arrow-right', 'm')}</button></div>
      <dl class="vals">${[['heart', 'Heart', 'hrt'], ['zap', 'Energy', 'en'], ['wind', 'Stress', 'st']].map(([i, n, c]) => `<div class="${c}">${ic(i)}<dd></dd><dt>${n}</dt></div>`).join('')}</dl>
      <div class="strip" role="slider" tabindex="0" aria-label="Move through the day" aria-valuemin="0" aria-valuemax="${D.NOW}"><i class="glow"></i><i class="orb sunny"></i><i class="orb moony"></i><div class="track"></div><i class="needle"></i><i class="ph pe"></i><i class="ph phh"></i></div>
    </div><div class="under"></div></div></div>
    <div class="edge"></div><header class="bar"><span class="day"></span><b class="mid"></b><span class="right"><i class="sync-g">${syncMark}</i><button class="round glass tap" data-go="connections" aria-label="Connections">${ic('link')}</button></span></header></section>`);
  const $ = (s) => p.querySelector(s); const time = app.time; const strip = $('.strip'); const track = $('.track'); let H = 0; let X0 = 0; let tiles = []; const el = { m1: $('.m1'), m2: $('.m2'), hr: $('.hrt dd'), en: $('.en dd'), st: $('.st dd'), day: $('.day'), pe: $('.pe'), ph: $('.phh'), sun: $('.sunny'), moon: $('.moony'), glow: $('.glow'), d: $('.sky .d'), u: $('.sky .u'), now: $('.nowb') };
  const base = () => H - GROUND - LABEL; const yE = (v) => base() - 6 - v / 100 * Math.min(150, base() * 0.6); const yH = (v) => base() - 4 - clamp((v - 42) / 125, 0, 1) * Math.min(150, base() * 0.62);
  const smooth = (a) => (i) => { let s = 0; let c = 0; for (let k = -2; k <= 2; k++) { const v = a[i + k]; if (v !== undefined) { s += v; c++; } } return s / c; }; const sh = smooth(D.S.hr); const se = smooth(D.S.en);
  const val = (f, t) => { const x = clamp(t / 5, 0, D.N - 1); const i = Math.floor(x); return f(i) + (f(Math.min(D.N - 1, i + 1)) - f(i)) * (x - i); };
  function tile(d) { // one day of the view, drawn once
    const c = tiles[d]; if (!c || c.done) return; c.done = true; const k = Math.min(3, devicePixelRatio || 1); c.width = Math.round(DW * k); c.height = Math.round(H * k); const g = c.getContext('2d'); g.scale(k, k); const t0 = d * D.DAY; const x = (t) => (t - t0) * PPM; const B = base();
    const ridge = (f, y, fill, line, w) => { const pts = []; for (let i = d * 288 - 1; i <= (d + 1) * 288 + 1; i++) if (i >= 0 && i < D.N) pts.push([x(i * 5), y(f(i))]); if (t0 + D.DAY > D.NOW && pts.length) pts.push([x(D.NOW), y(f(D.N - 1))]); if (pts.length < 3) return; const l = new Path2D(path(pts)); const a = new Path2D(`${path(pts)}L${pts.at(-1)[0]} ${B + 1}L${pts[0][0]} ${B + 1}Z`); const gr = g.createLinearGradient(0, B - 150, 0, B); gr.addColorStop(0, fill); gr.addColorStop(1, css('--ridge-c')); g.fillStyle = gr; g.fill(a); g.strokeStyle = line; g.lineWidth = w; g.lineJoin = 'round'; g.stroke(l); };
    ridge(se, yE, css('--ridge-b'), css('--energy'), 2); ridge(sh, yH, css('--ridge-a'), css('--heart'), 2.5);
    g.fillStyle = css('--canvas'); g.fillRect(0, B, DW, H - B); // the ground: sleep, then steps
    for (const n of D.NIGHTS) for (const s of n.stages) { if (s.b < t0 || s.a > t0 + D.DAY) continue; const hh = [7, 14, 22, 32][s.stage]; g.fillStyle = css(`--s${s.stage}`); g.beginPath(); g.roundRect(x(s.a), B + 38 - hh, Math.max(2, (s.b - s.a) * PPM - 1), hh, 2.5); g.fill(); }
    g.fillStyle = css('--ink-3'); for (let q = 0; q < 96; q++) { let s = 0; for (let j = 0; j < 3; j++) { const i = d * 288 + q * 3 + j; if (i < D.N && D.S.stage[i] < 0) s += Math.max(0, D.S.steps[i] - (i % 288 ? D.S.steps[i - 1] : 0)); } if (s < 12) continue; const hh = Math.min(34, 3 + Math.sqrt(s) * 0.92); g.beginPath(); g.roundRect(q * 7 + 1, B + 38 - hh, 5, hh, 2); g.fill(); }
    const fs = Math.min(18, 12 * app.ts); g.font = `500 ${fs}px ${css('--ui')}`; g.textAlign = 'center'; g.fillStyle = css('--ink-2'); for (let hq = 3; hq < 24; hq += 3) { const t = t0 + hq * 60; if (t < D.END) g.fillText(D.clock(t).replace(':00', ''), x(t), H - 7); }
    if (d === 6) { const s = x(6 * D.DAY + D.SET); g.fillStyle = css('--sun'); g.beginPath(); g.arc(s, B + 26, 6, Math.PI, 0); g.fill(); g.fillRect(s - 11, B + 28, 22, 2); }
    if (d === 7) { g.save(); g.translate(x(7 * D.DAY + 390) - 9, B + 13); g.scale(0.76, 0.76); g.strokeStyle = css('--ink-2'); g.lineWidth = 2.4; g.lineCap = 'round'; g.beginPath(); g.arc(12, 13, 8, 0, 7); g.moveTo(12, 9); g.lineTo(12, 13); g.lineTo(14, 15); g.moveTo(5, 3); g.lineTo(2, 6); g.moveTo(22, 6); g.lineTo(19, 3); g.stroke(); g.restore(); }
    if (d > 0) { g.fillStyle = css('--ink'); g.font = `600 ${fs}px ${css('--ui')}`; g.textAlign = 'left'; g.fillText(d === 6 ? 'Today' : d === 7 ? 'Tomorrow' : D.DAYS[d].short, 5, H - 7); g.fillStyle = css('--line'); g.fillRect(0, B + 4, 1, H - B - 4); } freeze(c);
  }
  function layout() {
    H = strip.clientHeight; if (!H) return; X0 = Math.round(W * 0.7); strip.style.setProperty('--x0', `${X0}px`); strip.style.setProperty('--b', `${base()}px`);
    track.replaceChildren(); tiles = []; for (let d = 0; d < 8; d++) { const c = document.createElement('canvas'); c.style.cssText = `left:${d * DW}px;width:${DW}px;height:${H}px`; tiles.push(c); track.append(c); }
    for (const a of D.ACTS) { const m = (a.a + a.b) / 2; const b = h(`<button class="ev tap" aria-label="${a.name}">${ic(a.icon, 'm')}</button>`); let top = 1e9; for (let t = m - 45; t < m + 45; t += 5) top = Math.min(top, yH(val(sh, t)), yE(val(se, t))); b.style.left = `${m * PPM - 24}px`; b.style.top = `${Math.max(0, top - 56)}px`; b.act = a; track.append(b); }
    const d = Math.floor(time.t / D.DAY); [d, d + 1, d - 1].forEach(tile); let rest = [0, 1, 2, 3, 4, 5, 6, 7]; const idle = () => { const n = rest.pop(); if (n === undefined) return; tile(n); setTimeout(idle, 24); }; setTimeout(idle, 60); frame(time.t);
  }
  let ld = -1; let lm = '';
  function frame(t) {
    if (!H) return; const c = clamp(t, 0, D.NOW); track.style.transform = `translate3d(${(X0 - t * PPM).toFixed(2)}px,0,0)`; el.pe.style.transform = `translate3d(0,${yE(val(se, c)).toFixed(2)}px,0)`; el.ph.style.transform = `translate3d(0,${yH(val(sh, c)).toFixed(2)}px,0)`;
    const m = c % D.DAY; const f = (m - D.RISE) / (D.SET - D.RISE); const up = Math.sin(Math.PI * clamp(f, -0.12, 1.12)); const arc = Math.min(base() - 34, 190); const y = base() - 16 - up * arc; const nf = m > D.SET ? (m - D.SET) / (D.DAY - D.SET + D.RISE) : (m + D.DAY - D.SET) / (D.DAY - D.SET + D.RISE); const my = base() - 16 - Math.sin(Math.PI * clamp(nf, 0, 1)) * arc * 0.86;
    el.sun.style.transform = `translate3d(0,${y.toFixed(1)}px,0)`; el.sun.style.opacity = f > -0.1 && f < 1.1 ? 1 : 0; el.moon.style.transform = `translate3d(0,${my.toFixed(1)}px,0)`; el.moon.style.opacity = f < -0.02 || f > 1.02 ? 1 : 0;
    el.glow.style.transform = `translate3d(0,${y.toFixed(1)}px,0)`; el.glow.style.opacity = f > -0.1 && f < 1.1 ? (0.25 + 0.75 * D.sunAt(c) / 100).toFixed(2) : 0; const day = clamp((up - 0.12) / 0.4, 0, 1); el.d.style.opacity = day.toFixed(3); el.u.style.opacity = (1 - Math.min(1, Math.abs(up - 0.08) / 0.42)).toFixed(3);
  }
  function words(t, i) {
    const c = clamp(t, 0, D.NOW); const live = time.live; put(el.m1, live ? 'Now' : D.clock(Math.round(c / 5) * 5)); put(el.m2, D.moment(c)); put(el.hr, String(Math.round(D.S.hr[i]))); put(el.en, String(Math.round(D.S.en[i]))); put(el.st, String(Math.round(D.S.st[i])));
    const d = Math.min(6, Math.floor(c / D.DAY)); if (live !== lm) { lm = live; el.now.classList.toggle('on', !live); el.now.tabIndex = live ? -1 : 0; } if (d !== ld) { ld = d; put(el.day, `${d > 4 ? D.dayName(d) : D.DAYS[d].long}, Dec ${D.DAYS[d].n}`); put(p.querySelector('.mid'), d > 4 ? D.dayName(d) : D.DAYS[d].long); tile(d); tile(d - 1); tile(d + 1); }
    clearTimeout(words.t); words.t = setTimeout(() => { strip.setAttribute('aria-valuenow', Math.round(c)); strip.setAttribute('aria-valuetext', `${D.clock(c)}, ${D.moment(c)}, heart ${Math.round(D.S.hr[i])}, energy ${Math.round(D.S.en[i])}`); under(c); }, 90);
  }
  let li = -1; p.off = time.on((t, i) => { frame(t); if (i !== li || time.live !== lm) { li = i; words(t, i); } });
  // below the view: the night before the chosen moment, and that day so far
  const U = $('.under'); let ud = -1; let uk = '';
  function under(c) {
    const d = Math.min(6, Math.floor(c / D.DAY)); const n = D.NIGHTS[d]; const key = `${d}`; const i = D.idx(c); if (d !== ud) { ud = d; p.night = n; const w = W - 68; const today = d === 6;
      U.innerHTML = `<button class="panel tap slp" data-go="sleep"><span class="ph2"><h2>${n.score > 80 ? 'A good night' : n.score > 70 ? 'A fair night' : 'A restless night'}</h2><b>${D.dur(n.asleep)}</b></span>${hypno(n, w, 78)}<span class="ends cap"><i>${D.clock(n.a)}</i><i>${D.clock(n.b)}</i></span></button>
        <div class="panel mv"><span class="ph2"><h2>Moved</h2><b class="stp"></b></span><div class="hb"></div><span class="ends cap"><i>12 AM</i><i>Noon</i><i>12 AM</i></span><p class="inl"><span>${ic('trending-up', 'm')}<b class="fl"></b> floors</span><span>${ic('flame', 'm')}<b class="cl"></b> cal</span></p></div>
        ${today ? `<div class="panel bdy"><h2>All in your usual range</h2>${D.BODY.map((b) => `<div class="br"><span>${b.name}</span>${range(b)}<b>${b.v}<small> ${b.unit}</small></b></div>`).join('')}</div><button class="panel tap trn" data-go="training"><span class="ph2"><h2>${D.TRAIN.word} tomorrow</h2>${ic('chevron-right')}</span><p class="dim small">Today's hike was a big one. Full strength again in about ${D.TRAIN.recover} hours.</p></button>` : ''}`; uk = ''; }
    const s = Math.round(D.S.steps[i]); if (uk !== `${key}${s}`) { uk = `${key}${s}`; put(U.querySelector('.stp'), `${D.num(s)} steps`); put(U.querySelector('.fl'), D.num(D.S.floors[i])); put(U.querySelector('.cl'), D.num(D.S.cal[i])); U.querySelector('.hb').innerHTML = hours(d, W - 68, 56, c); }
  }
  let k0 = 0; drag($('.hero'), { axis: 'x', slop: 8, when: (e) => !e.target.closest('.nowb'), start: () => { time.hold(); strip.classList.add('held'); return true; }, move: ({ dx }) => time.by(-dx / PPM), end: ({ vx }) => { strip.classList.remove('held'); time.release(-vx / PPM); }, tap: ({ x, y, e }) => { const ev = e.target.closest('.ev'); if (ev) { openAct(app, ev.act); return; } const r = strip.getBoundingClientRect(); if (y > r.top + 30) time.glide(Math.round((time.t + (x - r.left - X0) / PPM) / 5) * 5); } });
  $('.hero').addEventListener('pointerdown', () => { if (time.raf || time.sp.raf) time.hold(); }); el.now.addEventListener('click', () => { buzz(); time.now(); });
  strip.addEventListener('keydown', (e) => { const s = { ArrowLeft: -5, ArrowRight: 5, PageUp: -60, PageDown: 60 }[e.key]; if (s) { e.preventDefault(); time.set(time.t + s); } if (e.key === 'End') time.now(); });
  p.addEventListener('click', (e) => { const g = e.target.closest('[data-go]')?.dataset.go; if (!g) return; if (g === 'sleep') app.push(sleepPage(app, p.night)); if (g === 'connections') app.push(connectionsPage(app)); if (g === 'training') { app.tab('acts'); app.stacks.acts.pages[0].train?.(); } });
  p.dataset.title = 330; p.mounted = () => { layout(); under(clamp(time.t, 0, D.NOW)); scroller(p); pullToSync(p, app); }; p.again = () => { if ($('.scroll').scrollTop > 8) $('.scroll').scrollTo({ top: 0, behavior: 'smooth' }); else time.now(); }; p.theme = () => layout(); void k0;
  return p;
}

export function actRow(a, app) { const day = D.dayName(Math.floor(a.a / D.DAY)); return `<button class="row act" data-act="${a.id}"><span class="aic">${ic(a.icon)}</span><span class="t"><b>${a.name}</b><small>${day}, ${D.clock(a.a)}</small></span><span class="v"><b>${a.mi ? `${a.mi.toFixed(1)} mi` : D.dur(a.b - a.a)}</b><small>${a.mi ? D.dur(a.b - a.a) : `${a.hr} bpm`}</small></span></button>`; }
function activities(app) {
  const list = () => { const el = h(`<div><button class="maphero tap" data-act="walnut" aria-label="Walnut Creek loop"><span class="mh-t"><b>Walnut Creek loop</b><span>Today, 11.1 mi, 2,620 ft up</span></span></button><h2>Earlier</h2><div class="list">${D.ACTS.slice(1).map((a) => actRow(a, app)).join('')}</div></div>`); const m = map({ pad: [18, 24, 132, 24], places: false }); m.set(hike.n * 0.47, false); el.querySelector('.maphero').prepend(m.el); return el; };
  const p = page({ title: 'Activities', back: false, body: `${seg(['This week', 'Training'])}<div class="segbox"></div>` }); const box = p.querySelector('.segbox'); let s;
  const show = (i) => swap(box, i ? () => trainingBody(app) : list, i ? 1 : -1); p.train = () => { s.go(1); show(1); }; p.mounted = () => { box.append(list()); s = bindSeg(p.querySelector('.seg'), show); scroller(p); pullToSync(p, app); };
  p.addEventListener('click', (e) => { const a = e.target.closest('[data-act]'); if (a) openAct(app, D.ACTS.find((x) => x.id === a.dataset.act)); }); return p;
}
export function openAct(app, a) { app.push(a.id === 'walnut' ? hikePage(app) : actPage(app, a)); }

function hikePage(app) {
  const p = h(`<section class="page hike" aria-label="Walnut Creek loop"><div class="scroll"><div class="lift"><div class="mapbox"></div><div class="hk"><div class="hk-h"><h1><span class="big">Walnut Creek loop</span></h1><p class="dim"></p></div><dl class="tri"><div><dd></dd><dt></dt></div><div><dd></dd><dt></dt></div><div><dd></dd><dt></dt></div></dl><div class="chart"></div><div class="more"></div></div></div></div><div class="edge"></div><header class="bar"><button class="round glass tap" data-back aria-label="Back">${ic('chevron-left')}</button><b class="mid">Walnut Creek loop</b><span class="right"></span></header></section>`);
  const m = map({ pad: [app.top + 14, 30, 30, 30], zoom: 1.9 }); p.querySelector('.mapbox').append(m.el); const dd = [...p.querySelectorAll('.tri dd')]; const dt = [...p.querySelectorAll('.tri dt')]; const sub = p.querySelector('.hk-h p'); let on = false;
  const say = (q) => { if (!on) { put(sub, `Today, 8:52 AM to 2:31 PM`); ['11.1', '2,620', '121'].forEach((v, i) => put(dd[i], v)); ['miles', 'feet up', 'average bpm'].forEach((v, i) => put(dt[i], v)); return; } const a = hike.along(q); const t = hike.timeAt(q); put(sub, `${D.clock(t)}, ${D.moment(t).toLowerCase()}`); [a[3].toFixed(1), D.num(a[2]), String(Math.round(hike.hr(q)))].forEach((v, i) => put(dd[i], v)); ['miles in', 'feet high', 'bpm'].forEach((v, i) => put(dt[i], v)); };
  const pr = profile({ H: 150, onMove: (q) => { m.at(q); say(q); }, onHold: (v) => { on = v; m.lean(v); say(m.q); } }); p.querySelector('.chart').append(pr.el); const q0 = hike.n * 0.415; m.set(q0, false); pr.at(q0); say(q0); p.scrub = (q) => { on = true; m.set(q, true); pr.at(q); say(q); };
  p.querySelector('.more').innerHTML = moreAbout(D.HIKE); p.dataset.title = 330; p.mounted = () => scroller(p); return p;
}
export const ZONES = [['Easy', 118, 's1'], ['Steady', 126, 's2'], ['Hard', 71, 's0'], ['Very hard', 24, 'heart']];
export const zones = (z = ZONES) => { const s = z.reduce((q, x) => q + x[1], 0); return `<div class="zn">${z.map(([, v, c]) => `<i style="flex:${v / s};background:var(--${c})"></i>`).join('')}</div><div class="znl">${z.map(([n, v, c]) => `<span><i style="background:var(--${c})"></i>${n}<b>${D.dur(v)}</b></span>`).join('')}</div>`; };
const moreAbout = (a) => `<div class="panel"><h2>How hard it was</h2>${zones(a.id === 'walnut' ? ZONES : [['Easy', Math.round((a.b - a.a) * 0.42), 's1'], ['Steady', Math.round((a.b - a.a) * 0.38), 's2'], ['Hard', Math.round((a.b - a.a) * 0.2), 's0']])}</div><div class="list facts">${[['clock', 'Time out', D.dur(a.b - a.a)], a.mi && ['gauge', a.kind === 'Run' ? 'Average pace' : 'Average speed', a.kind === 'Run' ? '10:00 a mile' : `${(a.mi / ((a.b - a.a) / 60)).toFixed(1)} mph`], ['heart', 'Fastest heart', `${a.max} bpm`], ['flame', 'Energy used', `${D.num(a.cal)} cal`]].filter(Boolean).map(([i, n, v]) => `<div class="row">${ic(i)}<span class="t">${n}</span><b class="v">${v}</b></div>`).join('')}</div>`;
export function actPage(app, a) { // an activity with no map: its heart line leads
  const W = app.screen.clientWidth - 32; const H = 190; const pts = []; const len = a.b - a.a; for (let m = 0; m <= len; m += 0.5) { const v = D.hrAt(a.a + m) + (a.kind === 'Strength' ? 15 * Math.max(-0.7, Math.sin(m * 1.25)) : 5 * Math.sin(m * 0.9) * Math.sin(m * 0.31) + 2.5 * Math.sin(m * 2.3)) - 14 * Math.exp(-m / 2.5); pts.push([m / len * W, H - 12 - (v - 50) / 125 * (H - 30)]); } const l = path(pts);
  const p = page({ title: a.name, body: `<p class="dim sub">${D.dayName(Math.floor(a.a / D.DAY))}, ${D.clock(a.a)} to ${D.clock(a.b)}</p><svg class="solo" viewBox="0 0 ${W} ${H}" width="100%" height="${H}" aria-hidden="true"><path d="${l}L${W} ${H}L0 ${H}Z" fill="var(--ridge-a)"/><path d="${l}" fill="none" stroke="var(--heart)" stroke-width="2.5"/></svg><dl class="tri">${[[a.mi ? a.mi.toFixed(1) : D.dur(a.b - a.a), a.mi ? 'miles' : 'time'], [a.hr, 'average bpm'], [a.cal, 'cal']].map(([v, n]) => `<div><dd>${v}</dd><dt>${n}</dt></div>`).join('')}</dl>${moreAbout(a)}` }); p.mounted = () => scroller(p); return p;
}

export function d1(screen) {
  const app = new App(screen, [{ id: 'today', label: 'Today', icon: 'sunrise', make: today }, { id: 'acts', label: 'Activities', icon: 'route', make: activities }, { id: 'apps', label: 'Apps', icon: 'layout-grid', make: appsPage, dot: true }, { id: 'watch', label: 'Watch', icon: 'watch', make: watchPage }]);
  app.time = new Time(); app.openAct = openAct; return ready(app);
}
// Shared by all directions: theme changes, page addresses, clean-up.
export function ready(app) {
  app.bar.style.setProperty('--n', app.tabs.length); app.ts = +getComputedStyle(document.documentElement).getPropertyValue('--ts') || 1; app.top = parseFloat(getComputedStyle(app.bar).getPropertyValue('bottom')) >= 0 ? (() => { const x = h('<i style="position:absolute;top:var(--top)"></i>'); app.screen.append(x); const v = x.offsetTop; x.remove(); return v; })() : 59;
  const th = () => Object.values(app.stacks).forEach((s) => s.pages.forEach((p) => p.theme?.())); addEventListener('theme', th); app.dispose = () => { removeEventListener('theme', th); app.time?.hold(); };
  app.go = (name, q) => { const at = q?.get('at'); app.tab(app.tabs[0].id, true); if (at) app.time.set(D.NOW - +at); if (name) openByName(app, name, q); const y = q?.get('y'); if (y) setTimeout(() => { const s = app.stack.pages.at(-1).querySelector('.scroll'); if (s) s.scrollTop = +y; }, 120); }; return app;
}
void Spring;
