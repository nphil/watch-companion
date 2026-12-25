// The clock of the main screen. The dial stands still and is a real one: twelve hours, an hour hand, a minute hand. Around it
// lie the last eleven hours as bars, each at its own place on the clock, the older the paler; the hour after the mark is
// always empty, so nothing ever stands in the future. Turning: the hands fold into the middle, which opens and tells the
// time in figures; when it rests they swing out again, to the moment chosen.
import { mix } from './themes.mjs';
import { icPaths, ic as icon } from '../mock/js/icons.js';
import { Spring, Time, clamp } from './time.js';
import * as D from '../mock/js/data.js';

const TAU = Math.PI * 2; const mod = (a, b) => ((a % b) + b) % b; const soft = (x) => { const k = clamp(x, 0, 1); return k * k * (3 - 2 * k); };
export const MEASURES = [
  { key: 'heart', name: 'Heart', icon: 'heart', unit: 'bpm', bar: (i) => clamp((D.S.hr[i] - 40) / 125, 0.03, 1), say: (i) => Math.round(D.S.hr[i]) },
  { key: 'energy', name: 'Energy', icon: 'zap', unit: 'energy', bar: (i) => D.S.en[i] / 100, say: (i) => Math.round(D.S.en[i]) },
  { key: 'stress', name: 'Stress', icon: 'wind', unit: 'stress', bar: (i) => D.S.st[i] / 100, say: (i) => Math.round(D.S.st[i]) },
];
const OFF = [[6 * D.DAY + 412, 6 * D.DAY + 446]]; // the watch lay beside the sink for half an hour
const has = (t) => t >= 0 && t <= D.NOW && !OFF.some(([a, b]) => t >= a && t < b);
const BARS = { in: 0.815, out: 0.985 }; const BAND = 0.785;

// ---- the night as one line whose colour runs from stage to stage
const nights = new Map();
const night = (t, n, i) => { const key = `${t.id}${i}`; if (!nights.has(key)) { const ink = [t.awake, t.light, t.dreaming, t.deep]; const at = (q) => ink[(n.stages.find((s) => q < s.b) ?? n.stages.at(-1)).stage]; const out = []; for (let q = n.a; q < n.b; q += 4) out.push(mix(mix(at(Math.max(n.a, q - 9)), at(Math.min(n.b - 1, q + 9)), 0.5), at(q), 0.4)); nights.set(key, out); } return nights.get(key); };

function sign(g, icon, x, y, t) { g.fillStyle = t.ground; g.beginPath(); g.arc(x, y, 11, 0, TAU); g.fill(); g.save(); g.translate(x - 7.5, y - 7.5); g.scale(15 / 24, 15 / 24); g.strokeStyle = t.ink; g.lineWidth = 2.3; g.lineCap = g.lineJoin = 'round'; for (const m of icPaths[icon].matchAll(/ d="([^"]+)"/g)) g.stroke(new Path2D(m[1])); g.restore(); }

/** The bars, dots, night and activities around the dial, for the moment `t`. */
export function drawRing(g, R, t, { face, theme, measure, grown = 1, mini = false }) {
  const span = face.wheel ? D.DAY : 720; const ahead = face.wheel ? 180 : 60; const turn = face.wheel ? -t / span * TAU : 0; const { n, w, butt, blocks } = face.bars; const step = span / n; const deep = (BARS.out - BARS.in) * R; const r0 = BARS.in * R;
  const at = (m, r) => { const a = m / span * TAU + turn; return [Math.sin(a) * r, -Math.cos(a) * r]; }; const wide = Math.max(mini ? 1 : 2, TAU * r0 / n * w); const colour = theme[measure.key];
  g.lineCap = butt ? 'butt' : 'round'; g.lineWidth = wide; const cap = butt ? 0 : wide / 2;
  for (let i = 0; i < n; i++) {
    const p = i * step; const back = mod(t - p - 0.001, span); const q = t - back; if (back > span - ahead) { if (!mini) dot(p); continue; } // ahead of the mark there is nothing yet
    const from = Math.floor(q / D.STEP + 1e-6) * D.STEP; let sum = 0; let k = 0; for (let m = from; m < from + step - 0.5; m += D.STEP) if (has(m)) { sum += measure.bar(D.idx(m)); k++; }
    if (!k) { if (!mini) dot(p); continue; }
    const fresh = face.wheel ? 1 : 1 - 0.7 * soft((back - span * 0.45) / (span * 0.44)); const edge = soft((span - ahead - back) / (step * 2.2)); const tall = clamp(sum / k, 0, 1) * grown * (face.wheel ? 1 : 0.35 + 0.65 * edge); g.strokeStyle = colour; g.globalAlpha = fresh * (0.25 + 0.75 * edge);
    if (blocks && !mini) { const s = deep / blocks; const lit = Math.max(1, Math.ceil(tall * blocks + 0.15)); for (let b = 0; b < blocks; b++) { g.globalAlpha = (b < lit ? 1 : 0.15) * fresh; bar(p, r0 + b * s, r0 + (b + 1) * s - 2.2, 'butt'); } g.lineCap = butt ? 'butt' : 'round'; } else bar(p, r0 + cap, r0 + cap + Math.max(0.5, tall * (deep - cap * 2)));
  }
  g.globalAlpha = 1;
  function bar(p, a, b, c) { if (c) g.lineCap = c; const m = p + step / 2; const [x, y] = at(m, a); const [u, v] = at(m, b); g.beginPath(); g.moveTo(x, y); g.lineTo(u, v); g.stroke(); }
  function dot(p) { g.globalAlpha = theme.isDark ? 0.17 : 0.22; g.fillStyle = theme.line; const [x, y] = at(p + step / 2, r0 + 1.5); g.beginPath(); g.arc(x, y, Math.min(1.7, wide * 0.4), 0, TAU); g.fill(); }
  if (mini) return;
  // the band: a night, or something done
  const r = BAND * R; g.lineWidth = Math.max(5, R * 0.036); const c = g.lineWidth / 2 / r * span / TAU; const lo = t - (span - ahead); g.lineCap = 'butt'; const signs = [];
  const arc = (a, b, ink) => { g.strokeStyle = ink; g.beginPath(); g.arc(0, 0, r, a / span * TAU + turn - Math.PI / 2, b / span * TAU + turn - Math.PI / 2); g.stroke(); }; const end = (m, ink) => { g.fillStyle = ink; g.beginPath(); g.arc(...at(m, r), g.lineWidth / 2, 0, TAU); g.fill(); };
  const lay = (a, b, ink) => { const [x, y] = [Math.max(a, lo), Math.min(b, t)]; if (y - x < 4) return null; const [p, q] = [x + c, Math.max(x + c, y - c)]; end(p, ink(p)); end(q, ink(q)); return [p, q]; };
  D.NIGHTS.forEach((s, i) => { const tint = night(theme, s, i); const ink = (m) => tint[clamp(Math.floor((m - s.a) / 4), 0, tint.length - 1)]; const got = lay(s.a, s.b, ink); if (!got) return; for (let m = got[0]; m < got[1]; m += 4) arc(m, Math.min(got[1], m + 4.6), ink(m)); if (got[1] - got[0] > 90) signs.push([(got[0] + got[1]) / 2, 'moon']); });
  for (const e of D.ACTS) { const got = lay(e.a, e.b, () => theme.accent); if (got) { arc(got[0], got[1], theme.accent); if (got[1] - got[0] > 60) signs.push([(got[0] + got[1]) / 2, e.icon]); } }
  for (const [m, icon] of signs) sign(g, icon, ...at(m, r), theme);
}
export function drawPlate(cv, S, face, theme, ratio = Math.min(3, devicePixelRatio || 1)) { cv.width = cv.height = Math.round(S * ratio); const g = cv.getContext('2d'); g.k = cv.width / 700; g.translate(cv.width / 2, cv.height / 2); g.scale(S / 200 * ratio, S / 200 * ratio); g.lineCap = 'round'; face.plate(g, theme); }
const mark = (face, t) => { const line = `<path d="M0 -78.5V-101.5" stroke="${t.ground}" stroke-width="6" stroke-linecap="round"/><path d="M0 -78.5V-101.5" stroke="${t.spark}" stroke-width="2.6" stroke-linecap="round"/>`; return line + (face.mark === 'tri' ? `<path d="M0 -83L4.6 -75.4L-4.6 -75.4Z" fill="${t.spark}" stroke="${t.ground}" stroke-width="1"/>` : face.mark === 'ball' ? `<circle cy="-78.5" r="4.4" fill="${t.spark}" stroke="${t.ground}" stroke-width="1.6"/>` : ''); };

/** One small still picture of a face in a theme. */
export function still(S, face, theme, t = 6 * D.DAY + 10 * 60 + 9) {
  const cv = document.createElement('canvas'); const ratio = Math.min(3, devicePixelRatio || 1); drawPlate(cv, S, face, theme, ratio); const g = cv.getContext('2d'); g.setTransform(ratio, 0, 0, ratio, cv.width / 2, cv.height / 2); drawRing(g, S / 2, t, { face, theme, measure: MEASURES[0], mini: true });
  const h = face.hands(theme); const el = document.createElement('span'); el.className = 'mini'; el.style.width = el.style.height = `${S}px`; const m = mod(t, 720); el.append(cv);
  el.insertAdjacentHTML('beforeend', h ? `<svg viewBox="-100 -100 200 200"><g transform="rotate(${m / 2})">${h.hour}</g><g transform="rotate(${m % 60 * 6})">${h.minute}</g>${h.hub}</svg>` : `<b style="color:${theme.ink}">10:09</b>`); return el;
}

export class Dial {
  constructor(host, S, { onMoment }) {
    Object.assign(this, { host, S, R: S / 2, onMoment, measure: MEASURES[0], grown: 1, f: 0 }); host.style.width = host.style.height = `${S}px`;
    host.innerHTML = `<canvas class="plate"></canvas><canvas class="ring"></canvas><span class="said"></span><svg class="hands" viewBox="-100 -100 200 200"><g class="hh"></g><g class="mh"></g><g class="sh"></g><g class="hub"></g></svg><div class="hours">${Array.from({ length: 8 }, (_, i) => `<i>${i === 0 ? icon('moon') : i === 4 ? icon('sun') : ''}<b>${(i * 3) % 12 || 12}</b></i>`).join('')}</div><div class="disc"><b><span></span><small></small></b><i></i></div><svg class="mark" viewBox="-100 -100 200 200"></svg>`;
    const $ = (s) => host.querySelector(s); this.el = { plate: $('.plate'), ring: $('.ring'), hands: $('.hands'), hh: $('.hh'), mh: $('.mh'), sh: $('.sh'), hub: $('.hub'), disc: $('.disc'), h: $('.disc span'), ap: $('.disc small'), fact: $('.disc i'), said: $('.said'), mark: $('.mark') };
    this.time = new Time(D.NOW, 700, (t) => this.frame(t), () => this.fold(0)); this.folding = new Spring((f) => { this.f = f; this.pose(); }, 0, 340, 0.002, 0.74); this.growing = new Spring((x) => { this.grown = x; this.paint(); }, 1, 420, 0.004); this.touch(); this.beat();
  }
  look(face, theme) { const was = this.face; Object.assign(this, { face, theme }); drawPlate(this.el.plate, this.S, face, theme); const h = face.hands(theme); for (const [k, v] of [['hh', 'hour'], ['mh', 'minute'], ['sh', 'second'], ['hub', 'hub']]) this.el[k].innerHTML = h?.[v] ?? ''; this.el.mark.innerHTML = mark(face, theme); this.host.classList.toggle('wheel', !!face.wheel); this.hours ??= [...this.host.querySelectorAll('.hours i')]; if (was && was !== face) { this.folding.x = 1; this.folding.go(0, { r: 620, z: 0.6 }); this.grow(); } this.frame(this.time.t); this.pose(); }
  show(measure) { this.measure = measure; this.grow(); this.frame(this.time.t); }
  grow() { this.growing.x = 0.15; this.growing.go(1); }
  get span() { return this.face.wheel ? D.DAY : 720; }

  paint() { const ratio = Math.min(3, devicePixelRatio || 1); const cv = this.el.ring; const px = Math.round(this.S * ratio); if (cv.width !== px) cv.width = cv.height = px; const g = cv.getContext('2d'); g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, px, px); g.setTransform(ratio, 0, 0, ratio, px / 2, px / 2); drawRing(g, this.R, this.time.t, this); }
  frame(t) { this.paint(); const x = clamp(t, this.time.min, this.time.max); const shown = this.time.live ? this.time.max : Math.round(x / 5) * 5; const [a, b] = D.clock(shown).split(' '); this.el.h.textContent = a; this.el.ap.textContent = b; const fact = D.moment(x); this.el.fact.textContent = fact; this.el.said.textContent = fact; this.el.mark.style.transform = `rotate(${this.face.wheel ? 0 : t / 2}deg)`; if (this.face.wheel) this.hours.forEach((n, i) => { const a = (i * 180 - t) / D.DAY * TAU; const r = this.R * 0.66; n.style.transform = `translate(-50%,-50%) translate(${(Math.sin(a) * r).toFixed(1)}px,${(-Math.cos(a) * r).toFixed(1)}px)`; }); this.pose(); const k = Math.floor(t / 10); if (k !== this.k) { this.k = k; if (this.held) navigator.vibrate?.(5); } this.onMoment(x, this.time.live); }
  pose() { const f = this.face?.wheel ? 1 : this.f; const t = clamp(this.time.t, this.time.min, this.time.max); const out = Math.max(0, 1 - f); const { el } = this; const swing = -26 * f; // coming out they turn the last bit into place
    el.hh.style.transform = `rotate(${mod(t, 720) / 2 + swing}deg) scaleY(${out})`; el.mh.style.transform = `rotate(${mod(t, 60) * 6 + swing * 1.7}deg) scaleY(${out})`; el.sh.style.transform = `rotate(${(this.sec ?? 0) * 6}deg) scaleY(${this.time.live ? out : 0})`; el.hub.style.opacity = out > 0.02 ? 1 : 0; el.disc.style.transform = `scale(${clamp(f, 0, 1.1)})`; el.disc.style.opacity = clamp(f * 3, 0, 1); el.disc.firstElementChild.style.opacity = el.fact.style.opacity = clamp((f - 0.45) / 0.45, 0, 1); el.said.style.opacity = clamp(1 - f * 2.4, 0, 1); }
  fold(on) { if (this.face.wheel) return; this.folding.go(on, on ? { r: 300, z: 1 } : { r: 520, z: 0.62 }); }
  beat() { const step = () => { this.sec = Math.floor(Date.now() / 1000) % 60; if (this.face && !this.f) this.pose(); setTimeout(step, 1000 - Date.now() % 1000); }; step(); }

  touch() { // one finger: it leads one to one, a throw runs out, a tap goes there
    const { host, time } = this; let s = null; const angle = (e) => { const r = host.getBoundingClientRect(); return Math.atan2(e.clientY - r.top - r.height / 2, e.clientX - r.left - r.width / 2); };
    host.addEventListener('pointerdown', (e) => { if (s) return; s = { id: e.pointerId, x: e.clientX, y: e.clientY, a: angle(e), sum: 0, on: false, hist: [] }; try { host.setPointerCapture(e.pointerId); } catch {} if (time.raf || time.sp.raf) time.hold(); });
    host.addEventListener('pointermove', (e) => { if (!s || e.pointerId !== s.id) return; const a = angle(e); if (!s.on) { if (Math.hypot(e.clientX - s.x, e.clientY - s.y) < 5) return; s.on = this.held = true; s.a = a; time.hold(); this.fold(1); return; } let d = a - s.a; if (d > Math.PI) d -= TAU; if (d < -Math.PI) d += TAU; s.a = a; s.sum += d; s.hist.push([performance.now(), s.sum]); if (s.hist.length > 10) s.hist.shift(); time.by((this.face.wheel ? -1 : 1) * s.sum / TAU * this.span); });
    const up = (e) => { if (!s || e.pointerId !== s.id) return; const was = s; s = null; this.held = false; if (was.on) { const now = performance.now(); const q = was.hist.filter((p) => now - p[0] < 70); const v = q.length > 1 && e.type === 'pointerup' ? (q.at(-1)[1] - q[0][1]) / Math.max(8, q.at(-1)[0] - q[0][0]) : 0; time.release((this.face.wheel ? -1 : 1) * v / TAU * this.span); return; } const r = host.getBoundingClientRect(); const far = Math.hypot(e.clientX - r.left - this.R, e.clientY - r.top - this.R) / this.R; if (far < 0.7) { if (!time.live) this.now(); return; } this.fold(1); const p = ((was.a + Math.PI / 2) / TAU + 1) % 1; const back = this.face.wheel ? (p < 0.125 ? -p : 1 - p) * D.DAY : mod(time.t - p * 720, 720); time.glide(Math.round((time.t - (back > this.span - 60 ? 0 : back)) / 5) * 5); };
    host.addEventListener('pointerup', up); host.addEventListener('pointercancel', up);
  }
  now() { this.fold(1); this.time.glide(this.time.max); }
}
