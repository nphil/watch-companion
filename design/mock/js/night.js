// The night, drawn one way everywhere: a soft line that lies lower the deeper the sleep, and one arc on the ring.
// The app has the same figures in Packages/ScreenData (NightCurve). Stages: 0 awake, 1 light, 2 dreaming, 3 deep.
import { clamp } from './ui.js';

const LEVEL = [0.22, 0.7, 0.5, 0.96]; const SHORT = 5; // awake for less is a small notch
const level = (s) => LEVEL[s.stage];

// Three passes of a running mean: round like a bell, and never above or below what went in.
function soften(v, half) {
  const w = Math.max(1, Math.round(half / 1.5)); const n = v.length; let from = v;
  for (let pass = 0; pass < 3; pass++) { const to = new Array(n); let sum = 0; for (let i = -w; i <= w; i++) sum += from[clamp(i, 0, n - 1)]; for (let i = 0; i < n; i++) { to[i] = sum / (2 * w + 1); sum += from[clamp(i + w + 1, 0, n - 1)] - from[clamp(i - w, 0, n - 1)]; } from = to; }
  return from;
}
// How deep the line lies, 0 to 1 from the top, once per point of width.
function depths(n, W, half) {
  const k = W / (n.b - n.a); const out = new Array(Math.round(W) + 1).fill(0.7); const put = (a, b, v) => { for (let i = Math.max(0, Math.round(a)); i <= Math.min(W, Math.round(b)); i++) out[i] = v; }; const awake = [];
  n.stages.forEach((s, i) => { const a = (s.a - n.a) * k; const b = (s.b - n.a) * k; const near = [n.stages[i - 1], n.stages[i + 1]].filter((x) => x?.stage); const rest = near.length ? near.reduce((q, x) => q + level(x), 0) / near.length : level(s);
    if (s.stage) put(a, b, rest + (level(s) - rest) * clamp((b - a) / 13, 0.4, 1)); else { const small = s.b - s.a < SHORT; const w = Math.max(b - a, small ? 7 : 15) / 2; put(a, b, rest); awake.push([(a + b) / 2 - w, (a + b) / 2 + w, small ? rest - 0.13 : LEVEL[0]]); } });
  awake.forEach((x) => put(...x)); return soften(out, half);
}
// Where which colour is reached, in minutes; between two of them one runs into the other.
export function tints(n, soft, least = SHORT) {
  const out = []; for (const s of n.stages) { if (!s.stage && s.b - s.a < least) continue; const q = Math.min(soft, (s.b - s.a) / 2); for (const t of q * 2 < s.b - s.a ? [s.a + q, s.b - q] : [s.a + q]) out.push([t, s.stage]); } return out;
}
export const tintAt = (list, t) => { const i = list.findIndex((x) => x[0] >= t); if (i < 0) return `var(--s${list.at(-1)[1]})`; if (!i || list[i][1] === list[i - 1][1]) return `var(--s${list[i][1]})`; const [a, b] = [list[i - 1], list[i]]; return `color-mix(in oklab,var(--s${b[1]}) ${Math.round((t - a[0]) / (b[0] - a[0]) * 100)}%,var(--s${a[1]}))`; };

export const heights = (n, W, H, big) => depths(n, W, big ? 9.5 : 7.6).map((d) => Math.min(d * H, H - 2));
let made = 0;
export function line(n, W, H, big) {
  const id = `n${made++}`; const wide = big ? 3.6 : 3; const y = heights(n, W, H, big); const d = `M${y.map((v, i) => `${i} ${v.toFixed(2)}`).join('L')}`; const end = (big ? 14 : 11) / W; const len = n.b - n.a;
  const fade = `<linearGradient id="${id}f"><stop offset="0" stop-color="#000"/><stop offset="${end}" stop-color="#fff"/><stop offset="${1 - end}" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient><mask id="${id}m" maskUnits="userSpaceOnUse" x="0" y="0" width="${W}" height="${H}"><rect width="${W}" height="${H}" fill="url(#${id}f)"/></mask>`;
  const air = (g, c, o) => `<linearGradient id="${id}${g}" x1="0" y1="0" x2="0" y2="1">${[0, 0.3, 0.55, 0.8, 1].map((p) => `<stop offset="${p}" stop-color="${c}" stop-opacity="${(o * p ** 1.8).toFixed(3)}"/>`).join('')}</linearGradient>`;
  const body = (fill, stroke) => `<path d="${d}V0H0Z" fill="${fill}" stroke="none"/><path d="${d}" stroke="${stroke}"/>`;
  return `<svg class="hyp" viewBox="0 0 ${W} ${H}" width="100%" height="${H}" aria-hidden="true" fill="none" stroke-width="${wide}"><defs>${fade}${air('a', 'var(--s1)', 0.16)}${big ? air('h', 'currentColor', 0.5) : ''}<linearGradient id="${id}l" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="${W}" y2="0">${tints(n, (big ? 9 : 7) / W * len).map(([t, s]) => `<stop offset="${((t - n.a) / len).toFixed(4)}" stop-color="var(--s${s})"/>`).join('')}</linearGradient>${big ? `<clipPath id="${id}c"><rect class="cut" y="0" height="${H}"/></clipPath>` : ''}</defs><g mask="url(#${id}m)"><g class="all">${body(`url(#${id}a)`, `url(#${id}l)`)}</g>${big ? `<g class="one" clip-path="url(#${id}c)">${body(`url(#${id}h)`, 'currentColor')}</g>` : ''}</g></svg>`;
}
