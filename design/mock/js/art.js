// Charts and small drawings shared by all directions. Still charts are SVG (they follow the colours by themselves);
// the long timeline is canvas. Watch screens are drawn dot by dot at 176 x 176, black and white, as the watch shows them.
import { h, clamp, drag, Spring } from './ui.js';
import * as D from './data.js';
import { ROUTE } from './route.js';

export const css = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
export const path = (p) => { let s = `M${p[0][0].toFixed(1)} ${p[0][1].toFixed(1)}`; for (let i = 1; i < p.length - 1; i++) { const x = (p[i][0] + p[i + 1][0]) / 2; const y = (p[i][1] + p[i + 1][1]) / 2; s += `Q${p[i][0].toFixed(1)} ${p[i][1].toFixed(1)} ${x.toFixed(1)} ${y.toFixed(1)}`; } const l = p.at(-1); return `${s}L${l[0].toFixed(1)} ${l[1].toFixed(1)}`; };

// Sleep as four lanes, awake on top, deep at the bottom.
export function hypno(n, W, H, { lanes = [0, 2, 1, 3] } = {}) {
  const k = W / (n.b - n.a); const lh = H / 4; const bh = Math.max(7, lh * 0.62); const y = (g) => lanes.indexOf(g) * lh + (lh - bh) / 2; let link = ''; let b = '';
  n.stages.forEach((s, i) => { const x = (s.a - n.a) * k; const w = Math.max(3, (s.b - s.a) * k - 1); const p = n.stages[i - 1]; if (p) link += `M${x.toFixed(1)} ${(y(p.stage) + bh / 2).toFixed(1)}V${(y(s.stage) + bh / 2).toFixed(1)}`; b += `<rect x="${x.toFixed(1)}" y="${y(s.stage).toFixed(1)}" width="${w.toFixed(1)}" height="${bh.toFixed(1)}" rx="${Math.min(4, w / 2).toFixed(1)}" fill="var(--s${s.stage})"/>`; });
  return `<svg class="hyp" viewBox="0 0 ${W} ${H}" width="100%" height="${H}" preserveAspectRatio="none" aria-hidden="true"><path d="${link}" stroke="var(--ink-3)" stroke-opacity=".45" stroke-width="1" fill="none"/>${b}</svg>`;
}
// Where today's value sits inside his own usual range.
export const range = (b) => { const f = (v) => clamp((v - b.lo) / (b.hi - b.lo), 0, 1) * 100; return `<span class="rg"><i style="left:${f(b.usual[0])}%;right:${100 - f(b.usual[1])}%"></i><b style="left:${f(b.v)}%"></b></span>`; };
export const hours = (day, W, H, upto = 1e9) => { const b = []; for (let q = 0; q < 24; q++) { let s = 0; for (let k = 0; k < 12; k++) { const i = day * 288 + q * 12 + k; if (i < D.N && i * 5 <= upto) s += D.S.steps[i] - (i % 288 ? D.S.steps[i - 1] : 0); } b.push(s); } const m = Math.max(1200, ...b); const w = W / 24; return `<svg viewBox="0 0 ${W} ${H}" width="100%" height="${H}" preserveAspectRatio="none" aria-hidden="true">${b.map((v, i) => { const y = v < 1 ? 3 : Math.max(4, Math.sqrt(v / m) * H); return `<rect x="${(i * w + 1.5).toFixed(1)}" y="${(H - y).toFixed(1)}" width="${(w - 3).toFixed(1)}" height="${y.toFixed(1)}" rx="${Math.min(3.5, y / 2)}" fill="var(--${v < 1 ? 'line' : 'accent'})"/>`; }).join('')}</svg>`; };

// ---- map -------------------------------------------------------------------------------------------------
const P = ROUTE.pts; const LINE = path(P.map((p) => [p[0], p[1]]));
export const along = (q) => { const i = Math.min(P.length - 2, Math.floor(q)); const f = q - i; return P[i].map((v, k) => v + (P[i + 1][k] - v) * f); };
const HR = P.map((_, i) => { const t = invert(i); return D.hrAt(t); });
function invert(q) { let a = D.HIKE.a; let b = D.HIKE.b; for (let k = 0; k < 24; k++) { const m = (a + b) / 2; if (D.hikeAt(m) < q) a = m; else b = m; } return (a + b) / 2; }
export const hike = { pts: P, n: P.length - 1, timeAt: invert, hr: (q) => HR[Math.round(clamp(q, 0, P.length - 1))], along };
// The map is laid out at its closest zoom and scaled down, so leaning in never blurs it.
export function map({ zoom = 1.7, pad = [80, 40, 40, 40], places = true, r = 0 } = {}) {
  const el = h(`<div class="map"><div class="map-in"><img class="mdark" src="assets/relief-dark.webp" alt=""><img class="mlight" src="assets/relief-light.webp" alt=""><svg viewBox="0 0 ${ROUTE.w} ${ROUTE.h}"><path class="re" d="${LINE}"/><path class="rl" d="${LINE}"/></svg></div>${places ? ROUTE.places.map((p) => `<span class="plc">${p.name}</span>`).join('') : ''}<i class="mdot"></i></div>`);
  const inn = el.firstElementChild; const dot = el.querySelector('.mdot'); const pl = [...el.querySelectorAll('.plc')]; const xs = P.map((p) => p[0]); const ys = P.map((p) => p[1]); const bx = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
  let W = 0; let H = 0; let fit = 1; let q = 0; let z = 0; let top = 1; let plw = [];
  const paint = () => {
    if (!W) return; const s = fit * (1 + (zoom - 1) * z); const d = along(q); const fx = (bx[0] + bx[1]) / 2; const fy = (bx[2] + bx[3]) / 2; const cx = pad[3] + (W - pad[1] - pad[3]) / 2; const cy = pad[0] + (H - pad[0] - pad[2]) / 2;
    const x = clamp(cx - (fx + (d[0] - fx) * z) * s, W - ROUTE.w * s, 0); const y = clamp(cy - (fy + (d[1] - fy) * z) * s, H - ROUTE.h * s, 0);
    inn.style.transform = `translate3d(${x.toFixed(2)}px,${y.toFixed(2)}px,0) scale(${(s / top).toFixed(5)})`; dot.style.transform = `translate3d(${(x + d[0] * s).toFixed(2)}px,${(y + d[1] * s).toFixed(2)}px,0)`;
    ROUTE.places.forEach((p, i) => { if (pl[i]) { const px = x + p.x * s; const w = plw[i] ?? 80; const left = p.x < (bx[0] + bx[1]) / 2; const py = y + p.y * s; pl[i].style.opacity = py < pad[0] - 10 || py < pad[0] + 34 && px - w < 70 || py > H - 26 || px < 0 || px > W ? 0 : 1; pl[i].style.transform = `translate3d(${clamp(left ? px - w - 11 : px + 11, 8, W - w - 8).toFixed(1)}px,${(y + p.y * s - 9).toFixed(1)}px,0)`; } });
  };
  const size = () => { W = el.clientWidth; H = el.clientHeight; if (!W) return; fit = Math.max(W / ROUTE.w, Math.min((W - pad[1] - pad[3]) / (bx[1] - bx[0]), (H - pad[0] - pad[2]) / (bx[3] - bx[2]))); fit = Math.max(fit, H / ROUTE.h); top = fit * zoom; inn.style.width = `${ROUTE.w * top}px`; inn.style.height = `${ROUTE.h * top}px`; plw = pl.map((x) => x.offsetWidth); paint(); };
  new ResizeObserver(size).observe(el); const lean = new Spring((x) => { z = x; paint(); }, 0, 520); lean.eps = 0.001;
  return { el, at(v) { q = clamp(v, 0, P.length - 1); if (!lean.raf) paint(); }, lean(on) { lean.go(on ? 1 : 0); }, set(v, on) { q = v; lean.set(on ? 1 : 0); }, get q() { return q; } };
}

// Elevation as a hill, heart rate as the line above it. The finger anywhere on it moves the point.
export function profile({ H = 170, onMove, onHold, heart = true } = {}) {
  const el = h(`<div class="prof" data-x role="slider" tabindex="0" aria-label="Move along the hike" aria-valuemin="0" aria-valuemax="11"><div class="prof-svg"></div><i class="pn"></i>${heart ? '<i class="pd hrt"></i>' : ''}<i class="pd ele"></i><div class="prof-x"></div></div>`); const box = el.firstElementChild; const pn = el.querySelector('.pn'); const de = el.querySelector('.ele'); const dh = el.querySelector('.hrt');
  let W = 0; let q = 0; const lo = 1500; const hi = 4300; const ty = (f) => H - 8 - (f - lo) / (hi - lo) * (H * (heart ? 0.56 : 0.86)); const hy = (b) => 6 + (170 - b) / (170 - 90) * (H * 0.36); const L = P.at(-1)[3];
  const paint = () => { if (!W) return; const p = along(q); const x = p[3] / L * W; pn.style.transform = `translate3d(${x}px,0,0)`; de.style.transform = `translate3d(${x}px,${ty(p[2])}px,0)`; if (dh) dh.style.transform = `translate3d(${x}px,${hy(hike.hr(q))}px,0)`; };
  new ResizeObserver(() => { const w = el.clientWidth; if (!w || w === W) return; W = w; const e = P.filter((_, i) => i % 3 === 0).map((p) => [p[3] / L * W, ty(p[2])]); const line = path(e); const sm = P.map((p, i) => { let s = 0; let c = 0; for (let k = -5; k <= 5; k++) if (HR[i + k]) { s += HR[i + k]; c++; } return [p[3] / L * W, hy(s / c)]; }).filter((_, i) => i % 4 === 0);
    box.innerHTML = `<svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" aria-hidden="true"><defs><linearGradient id="gE" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--ridge-a)"/><stop offset="1" stop-color="var(--ridge-a)" stop-opacity=".35"/></linearGradient></defs><path d="${line}L${W} ${H}L0 ${H}Z" fill="url(#gE)"/><path d="${line}" fill="none" stroke="var(--sleep)" stroke-width="2.5" stroke-linecap="round"/>${heart ? `<path d="${path(sm)}" fill="none" stroke="var(--heart)" stroke-width="2.5" stroke-linecap="round"/>` : ''}</svg>`;
    el.querySelector('.prof-x').innerHTML = [0, 2, 4, 6, 8, 10].map((m) => `<span style="left:${m / L * W}px">${m || ''}${m === 10 ? ' mi' : ''}</span>`).join(''); paint(); }).observe(el);
  const say = () => { clearTimeout(say.t); say.t = setTimeout(() => { const p = along(q); el.setAttribute('aria-valuenow', p[3].toFixed(1)); el.setAttribute('aria-valuetext', `${p[3].toFixed(1)} miles, ${Math.round(p[2])} feet, ${Math.round(hike.hr(q))} beats a minute`); }, 90); };
  const byX = (x) => { const m = clamp(x / W, 0, 1) * L; let a = 0; let b = P.length - 1; while (b - a > 1) { const c = (a + b) >> 1; if (P[c][3] < m) a = c; else b = c; } const f = (m - P[a][3]) / (P[b][3] - P[a][3] || 1); q = a + f; paint(); onMove?.(q); say(); }; const sp = new Spring((x) => byX(x), 0, 200);
  const left = () => el.getBoundingClientRect().left; let off = 0;
  drag(el, { axis: 'x', slop: 4, start: ({ x0, dx }) => { onHold?.(true); off = left(); byX(x0 + dx - off); return true; }, move: ({ x }) => { sp.stop(); byX(x - off); }, end: () => onHold?.(false), tap: ({ x }) => { onHold?.(true); sp.x = along(q)[3] / L * W; sp.v = 0; sp.go(clamp(x - left(), 0, W)); clearTimeout(el.back); el.back = setTimeout(() => onHold?.(false), 1800); } });
  el.addEventListener('keydown', (e) => { const k = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (k) { e.preventDefault(); q = clamp(q + k * 8, 0, P.length - 1); paint(); onMove?.(q); say(); } });
  return { el, at(v) { q = v; paint(); } };
}

// ---- the watch's own screens, dot by dot --------------------------------------------------------------------
const SIZE = 176; const cv = (w, hh) => { const c = document.createElement('canvas'); c.width = w; c.height = hh; return c; };
function crisp(ctx, W, H, dark = 128) { const d = ctx.getImageData(0, 0, W, H); for (let i = 0; i < d.data.length; i += 4) { const on = d.data[i] * d.data[i + 3] / 255 > dark; d.data[i] = d.data[i + 1] = d.data[i + 2] = on ? 235 : 18; d.data[i + 3] = 255; } ctx.putImageData(d, 0, 0); }
const F = (n, w = 700) => `${w} ${n}px Manrope`;
function text(c, s, x, y, font, al = 'left') { c.font = font; c.textAlign = al; c.textBaseline = 'alphabetic'; c.fillText(s, x, y); }
const arc = (c, x, y, r, a, b, w) => { c.lineWidth = w; c.beginPath(); c.arc(x, y, r, a, b); c.stroke(); };
const win = (c, fn) => { c.save(); c.fillStyle = '#fff'; c.beginPath(); c.arc(144, 31, 31, 0, 7); c.fill(); c.fillStyle = '#000'; c.beginPath(); c.arc(144, 31, 28, 0, 7); c.fill(); c.fillStyle = c.strokeStyle = '#fff'; fn(c); c.restore(); };
// The design faces for the watch app "Sundial" and the others are ours; the numbers come from the same week.
export const SCREENS = {
  face(c, o = {}) { // the watch face with three places the wearer chooses
    const { style = 0, a = 'Steps', b = 'Sunset', w = 'Battery' } = o; const val = { Steps: [D.num(D.S.steps[D.N - 1]), 'STEPS'], Sunset: ['5:24', 'SUNSET'], Heart: [String(Math.round(D.S.hr[D.N - 1])), 'BPM'], Energy: [String(Math.round(D.S.en[D.N - 1])), 'ENERGY'], Date: ['22', 'DEC'], Climb: ['2,620', 'FEET UP'] };
    if (style === 0) { text(c, '4:12', 8, 112, F(66, 600)); } else if (style === 1) { text(c, '04', 14, 82, F(62, 800)); text(c, '12', 14, 134, F(62, 800)); c.fillRect(100, 74, 2, 60); text(c, 'TUE', 112, 98, F(20, 800)); text(c, '22', 112, 126, F(26, 800)); } else { for (let i = 0; i < 60; i += 1) { const t = i * Math.PI / 30; c.save(); c.translate(78, 104); c.rotate(t); c.fillRect(-1, -66, i % 5 ? 1 : 3, i % 5 ? 4 : 10); c.restore(); } for (const [an, l, wd] of [[126, 34, 8], [72, 54, 5]]) { c.save(); c.translate(78, 104); c.rotate(an * Math.PI / 180); c.beginPath(); c.roundRect(-wd / 2, -l, wd, l + 8, wd / 2); c.fill(); c.restore(); } }
    if (style === 0) { c.fillRect(12, 122, 152, 1); text(c, val[a][0], 16, 146, F(20, 700)); text(c, val[a][1], 16, 160, F(11, 800)); text(c, val[b][0], 160, 146, F(20, 700), 'right'); text(c, val[b][1], 160, 160, F(11, 800), 'right'); text(c, 'TUE 22', 14, 52, F(18, 800)); }
    else if (style === 1) { text(c, `${val[a][0]}`, 14, 160, F(19, 700)); text(c, val[a][1], 18 + c.measureText(val[a][0]).width, 160, F(11, 800)); }
    win(c, () => { if (w === 'Battery') { arc(c, 144, 31, 23, -Math.PI / 2, Math.PI * 2 * 0.49 - Math.PI / 2, 5); text(c, '19', 144, 35, F(20, 800), 'center'); text(c, 'DAYS', 144, 45, F(9, 800), 'center'); } else if (w === 'Sun') { arc(c, 144, 38, 20, Math.PI, Math.PI * 1.93, 3); c.beginPath(); c.arc(162, 32, 5, 0, 7); c.fill(); text(c, '1:12', 144, 48, F(13, 800), 'center'); } else { text(c, val.Heart[0], 144, 36, F(22, 800), 'center'); text(c, 'BPM', 144, 47, F(9, 800), 'center'); } });
  },
  tide(c) { text(c, 'HIGH', 14, 46, F(16, 800)); text(c, '6:41', 14, 82, F(38, 700)); c.beginPath(); for (let x = 0; x <= 176; x++) { const y = 126 - Math.cos((x - 118) / 27) * 18; x ? c.lineTo(x, y) : c.moveTo(0, y); } c.lineTo(176, 176); c.lineTo(0, 176); c.fill(); c.fillStyle = '#000'; for (let y = 150; y < 176; y += 5) c.fillRect(0, y, 176, 1); win(c, () => { text(c, '3.2', 144, 35, F(20, 800), 'center'); text(c, 'FEET', 144, 46, F(9, 800), 'center'); }); },
  sundial(c) { c.lineWidth = 2; for (let i = 0; i <= 12; i++) { const a = Math.PI + i * Math.PI / 12; const l = i % 3 ? 10 : 22; c.beginPath(); c.moveTo(80 + Math.cos(a) * 74, 142 + Math.sin(a) * 74); c.lineTo(80 + Math.cos(a) * (74 - l), 142 + Math.sin(a) * (74 - l)); c.stroke(); } const a = Math.PI * 1.88; c.beginPath(); c.moveTo(80, 142); c.lineTo(80 + Math.cos(a - .05) * 50, 142 + Math.sin(a - .05) * 50); c.lineTo(80 + Math.cos(a + .05) * 50, 142 + Math.sin(a + .05) * 50); c.fill(); c.fillRect(6, 142, 164, 2); text(c, '1 h 12 m of sun', 88, 163, F(15, 800), 'center'); win(c, () => { c.beginPath(); c.arc(144, 31, 9, 0, 7); c.fill(); for (let i = 0; i < 8; i++) { c.save(); c.translate(144, 31); c.rotate(i * Math.PI / 4); c.fillRect(-1.5, -20, 3, 7); c.restore(); } }); },
  pace(c) { text(c, '8:34', 10, 108, F(58, 700)); text(c, 'A MILE', 12, 52, F(15, 800)); for (let i = 0; i < 15; i++) { const hh = 8 + Math.abs(Math.sin(i * 1.3) * 22) + (i > 8 ? 8 : 0); c.fillRect(14 + i * 10, 160 - hh, 7, hh); } win(c, () => { text(c, '149', 144, 36, F(20, 800), 'center'); text(c, 'BPM', 144, 47, F(9, 800), 'center'); }); },
  camp(c) { text(c, 'BOIL', 14, 50, F(17, 800)); text(c, '3:48', 10, 106, F(58, 700)); c.lineWidth = 2; c.strokeRect(14.5, 124.5, 147, 13); c.fillRect(17, 127, 92, 8); text(c, 'Soak 10 min next', 88, 159, F(14, 800), 'center'); win(c, () => { arc(c, 144, 31, 22, -Math.PI / 2, 2.4, 6); }); },
  code(c) { text(c, 'PAIR', 14, 52, F(16, 800)); text(c, '482 061', 88, 108, F(38, 700), 'center'); text(c, 'Same on phone?', 88, 146, F(15, 800), 'center'); win(c, () => { c.lineWidth = 3.5; c.lineCap = 'round'; c.beginPath(); c.moveTo(134, 32); c.lineTo(141, 39); c.lineTo(155, 24); c.stroke(); }); },
  alarm(c) { text(c, 'ALARM', 14, 52, F(16, 800)); text(c, '6:30', 10, 110, F(58, 700)); text(c, 'Wed to Fri', 14, 146, F(17, 800)); win(c, () => { text(c, 'AM', 144, 37, F(17, 800), 'center'); }); },
};
const cache = {};
export function watchScreen(name, px, opts) { // px = size on the phone in points
  const c = cv(SIZE, SIZE); const x = c.getContext('2d', { willReadFrequently: true }); c.className = 'watch1'; c.style.width = c.style.height = `${px}px`; const cut = () => { x.globalCompositeOperation = 'destination-in'; x.fillStyle = '#000'; x.beginPath(); const k = 30; x.moveTo(k, 0); x.lineTo(SIZE - k, 0); x.lineTo(SIZE, k); x.lineTo(SIZE, SIZE - k); x.lineTo(SIZE - k, SIZE); x.lineTo(k, SIZE); x.lineTo(0, SIZE - k); x.lineTo(0, k); x.closePath(); x.arc(144, 31, 32, 0, 7); x.fill('nonzero'); x.globalCompositeOperation = 'source-over'; };
  c.setAttribute('role', 'img'); c.setAttribute('aria-label', 'Watch screen');
  if (name.startsWith('outland-')) { const im = cache[name] ??= new Image(); const go = () => { x.imageSmoothingEnabled = false; x.drawImage(im, 0, 0, SIZE, SIZE); cut(); }; if (!im.src) im.src = `assets/${name}.png`; if (im.complete && im.naturalWidth) go(); else im.addEventListener('load', go); return c; }
  const draw = (o) => { x.globalCompositeOperation = 'source-over'; x.clearRect(0, 0, SIZE, SIZE); x.fillStyle = '#000'; x.fillRect(0, 0, SIZE, SIZE); x.fillStyle = x.strokeStyle = '#fff'; SCREENS[name](x, o); crisp(x, SIZE, SIZE); cut(); }; draw(opts); c.redraw = draw; return c;
}
