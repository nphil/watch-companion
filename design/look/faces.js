// The clock faces. A face is its ticks, its numerals, its hands and how its bars look; everything else (what the ring shows,
// how it turns, how the hands fold away) is the same for all and lives in dial.js. Lengths in hundredths of the ring's radius.
import { mix } from './themes.mjs';

const TAU = Math.PI * 2; const at = (a, r) => [Math.sin(a) * r, -Math.cos(a) * r];
const spoke = (g, a, r0, r1) => { const [x, y] = at(a, r0); const [p, q] = at(a, r1); g.beginPath(); g.moveTo(x, y); g.lineTo(p, q); g.stroke(); };
const ring = (g, r) => { g.beginPath(); g.arc(0, 0, r, 0, TAU); g.stroke(); };
const disc = (g, r, x = 0, y = 0) => { g.beginPath(); g.arc(x, y, r, 0, TAU); g.fill(); };
const ticks = (g, n, r0, r1, w, skip = () => false) => { g.lineWidth = w; for (let i = 0; i < n; i++) if (!skip(i)) spoke(g, i / n * TAU, r0, r1); };
/** Numerals sit by the middle of their ink, not of their box. */
const numerals = (g, font, size, r, list, colour, { radial = false } = {}) => {
  g.font = `${size}px n-${font}`; g.textAlign = 'left'; g.textBaseline = 'alphabetic';
  for (const [hour, text] of list) {
    const a = hour / 12 * TAU; const [x, y] = at(a, r); const m = g.measureText(text); const w = m.actualBoundingBoxRight - m.actualBoundingBoxLeft; const h = m.actualBoundingBoxAscent - m.actualBoundingBoxDescent;
    g.save(); g.translate(x, y); if (radial) g.rotate(a); g.fillStyle = typeof colour === 'function' ? colour(hour) : colour; g.fillText(text, -w / 2, h / 2); g.restore();
  }
};
const ALL = Array.from({ length: 12 }, (_, i) => [i + 1, `${i + 1}`]); const FOUR = [[12, '12'], [3, '3'], [6, '6'], [9, '9']];
const ROMAN = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'].map((n, i) => [i + 1, n]);
const plate = (g, t, r = 76) => { const f = g.createRadialGradient(-26, -34, 6, 0, 0, r * 1.25); f.addColorStop(0, mix(t.panel, t.isDark ? t.ink : '#FFFFFF', t.isDark ? 0.045 : 0.5)); f.addColorStop(1, t.panel); g.fillStyle = f; disc(g, r); };

// ---- hands: drawn pointing up, `k` the ink they are made of
const rod = (w, up, down, k) => `<rect x="${-w / 2}" y="${-up}" width="${w}" height="${up + down}" rx="${w / 2}" fill="${k}"/>`;
const poly = (d, k) => `<path d="${d}" fill="${k}" fill-rule="evenodd"/>`;
const hub = (r, k, r2, k2) => `<circle r="${r}" fill="${k}"/>${r2 ? `<circle r="${r2}" fill="${k2}"/>` : ''}`;

export const faces = [
  { id: 'atelier', name: 'Atelier', bars: { n: 144, w: 0.46 }, mark: 'line',
    plate(g, t) { g.strokeStyle = t.ink3; ticks(g, 60, 73, 70, 0.55, (i) => i % 5 === 0); g.strokeStyle = t.ink; ticks(g, 12, 73, 65, 0.8); numerals(g, 'atelier', 13.5, 53, ALL, t.ink); },
    hands: (t) => ({ hour: rod(2.3, 41, 8, t.ink), minute: rod(1.6, 64, 10, t.ink), second: rod(0.8, 66, 17, t.spark), hub: hub(3.1, t.ink, 1.2, t.spark) }) },

  { id: 'studio', name: 'Studio', bars: { n: 144, w: 0.56 }, mark: 'line',
    plate(g, t) { plate(g, t); g.strokeStyle = t.ink2; ticks(g, 60, 72, 68.4, 0.7, (i) => i % 5 === 0); g.strokeStyle = t.ink; ticks(g, 12, 72, 65, 1.9); numerals(g, 'studio', 11.6, 54, ALL, t.ink); },
    hands: (t) => ({ hour: rod(5.8, 36, 0, t.ink), minute: rod(4.1, 57, 0, t.ink), second: rod(1.3, 62, 18, t.spark), hub: hub(4.7, t.spark, 1.3, t.panel) }) },

  { id: 'field', name: 'Field', bars: { n: 72, w: 0.62, butt: true }, mark: 'tri',
    plate(g, t) { g.strokeStyle = t.ink2; g.lineCap = 'butt'; ticks(g, 60, 74, 70.6, 0.8, (i) => i % 5 === 0); g.strokeStyle = t.ink; ticks(g, 12, 74, 68.5, 2.4, (i) => i === 0); g.fillStyle = t.spark; g.beginPath(); g.moveTo(-5.2, -75); g.lineTo(5.2, -75); g.lineTo(0, -66); g.fill(); numerals(g, 'field', 19.5, 54.5, ALL, t.ink); },
    hands: (t) => { const sword = (l, w) => `M0 ${-l}L${w} ${-l * 0.8}L${w * 0.62} 7L${-w * 0.62} 7L${-w} ${-l * 0.8}Z M0 ${-l * 0.86}L${-w * 0.42} ${-l * 0.77}L${-w * 0.3} ${-l * 0.3}L${w * 0.3} ${-l * 0.3}L${w * 0.42} ${-l * 0.77}Z`; return { hour: poly(sword(40, 4.6), t.ink), minute: poly(sword(65, 3.7), t.ink), second: `${rod(0.9, 58, 15, t.spark)}<path d="M0 -67L2.6 -58L-2.6 -58Z" fill="${t.spark}"/>`, hub: hub(3.6, t.ink, 1.4, t.spark) }; } },

  { id: 'roma', name: 'Roma', bars: { n: 144, w: 0.36 }, mark: 'line',
    plate(g, t) { g.strokeStyle = t.ink2; g.lineWidth = 0.5; ring(g, 73.5); ring(g, 69.5); ticks(g, 60, 73.5, 69.5, 0.5, (i) => i % 5 === 0); g.strokeStyle = t.ink; ticks(g, 12, 73.5, 69.5, 1.6); numerals(g, 'roma', 14.5, 57, ROMAN, t.ink, { radial: true }); g.strokeStyle = t.accent; g.globalAlpha = 0.34; g.lineWidth = 0.4; for (let i = 0; i < 24; i++) { g.save(); g.rotate(i / 24 * TAU); g.beginPath(); g.ellipse(0, -19, 9, 19, 0, 0, TAU); g.stroke(); g.restore(); } g.globalAlpha = 1; ring(g, 40); },
    hands: (t) => { const pomme = (l, c, r, w) => `M${-w} 9L${-w * 0.9} ${-c + r - 0.4}A${r} ${r} 0 1 0 ${w * 0.9} ${-c + r - 0.4}L${w} 9Z M0 ${-c - r * 0.58}A${r * 0.58} ${r * 0.58} 0 1 1 0 ${-c + r * 0.58}A${r * 0.58} ${r * 0.58} 0 1 1 0 ${-c - r * 0.58}Z M${-w * 1.5} ${-c - r + 0.7}Q${-w * 0.9} ${-l + 4} 0 ${-l}Q${w * 0.9} ${-l + 4} ${w * 1.5} ${-c - r + 0.7}Z`; return { hour: poly(pomme(42, 28, 4.9, 1.25), t.ink), minute: poly(pomme(66.5, 49, 3.9, 0.95), t.ink), second: `${rod(0.6, 66, 17, t.spark)}<circle cy="13" r="2.6" fill="${t.spark}"/>`, hub: hub(3.2, t.ink, 1.1, t.ground) }; } },

  { id: 'deco', name: 'Deco', bars: { n: 72, w: 0.4, butt: true }, mark: 'line',
    plate(g, t) { g.strokeStyle = t.accent; g.lineWidth = 0.6; ring(g, 74); ring(g, 72); g.lineCap = 'butt'; for (let i = 0; i < 60; i++) { const k = Math.abs(((i + 7.5) % 15) - 7.5); g.globalAlpha = 0.55; g.lineWidth = 0.5; spoke(g, i / 60 * TAU, 14 + k * 1.2, 37 - k * 1.6); } g.globalAlpha = 1; g.strokeStyle = t.ink; for (let i = 0; i < 12; i++) if (i % 3) for (const [d, r] of [[-0.052, 63], [0, 56], [0.052, 63]]) { g.lineWidth = d ? 1 : 1.9; spoke(g, i / 12 * TAU + d, 71, r); } numerals(g, 'deco', 21, 54.5, FOUR, t.ink); },
    hands: (t) => { const kite = (l, w, b) => `M0 ${-l}L${w} ${-l * b}L0 9L${-w} ${-l * b}Z M0 ${-l * 0.8}L${-w * 0.46} ${-l * b}L0 ${-l * 0.2}L${w * 0.46} ${-l * b}Z`; return { hour: poly(kite(41, 5.2, 0.5), t.ink), minute: poly(kite(66, 4.2, 0.4), t.ink), second: `${rod(0.7, 66, 14, t.spark)}`, hub: `<path d="M0 -5L5 0L0 5L-5 0Z" fill="${t.ink}"/><path d="M0 -2L2 0L0 2L-2 0Z" fill="${t.spark}"/>` }; } },

  { id: 'diver', name: 'Diver', bars: { n: 72, w: 0.66 }, mark: 'tri',
    plate(g, t) { plate(g, t); const glow = mix(t.isDark ? '#FFFFFF' : t.accent, t.energy, t.isDark ? 0.42 : 0.12); g.fillStyle = glow; if (t.isDark) { g.shadowColor = t.energy; g.shadowBlur = 16 * (g.k ?? 1); } g.beginPath(); g.moveTo(-9, -70); g.lineTo(9, -70); g.lineTo(0, -53); g.fill(); for (const h of [3, 6, 9]) { g.save(); g.rotate(h / 12 * TAU); g.beginPath(); g.roundRect(-3.3, -70, 6.6, 17, 1.6); g.fill(); g.restore(); } for (let i = 1; i < 12; i++) if (i % 3) disc(g, 4.6, ...at(i / 12 * TAU, 64)); g.shadowBlur = 0; g.strokeStyle = t.ink3; ticks(g, 60, 75, 72.6, 0.7); },
    hands: (t) => { const lume = mix(t.isDark ? '#FFFFFF' : t.panel, t.energy, t.isDark ? 0.42 : 0.25); const k = t.ink; return { hour: `<path d="M0 -43L4.4 -35L3 -33.6A9 9 0 0 1 3 -18.4L3 0L-3 0L-3 -18.4A9 9 0 0 1 -3 -33.6L-4.4 -35Z" fill="${k}"/><circle cy="-26" r="5.9" fill="${lume}"/>`, minute: `<path d="M0 -67L4 -58L2.7 0L-2.7 0L-4 -58Z" fill="${k}"/><path d="M0 -62.5L2.1 -57L1.4 -22L-1.4 -22L-2.1 -57Z" fill="${lume}"/>`, second: `${rod(0.9, 66, 14, t.spark)}<circle cy="-50" r="3.5" fill="${t.spark}"/><circle cy="-50" r="1.9" fill="${lume}"/>`, hub: hub(5, k, 1.7, t.spark) }; } },

  { id: 'pop', name: 'Pop', bars: { n: 72, w: 0.7 }, mark: 'ball',
    plate(g, t) { const k = { 12: t.heart, 3: t.energy, 6: t.accent, 9: t.stress }; numerals(g, 'pop', 27, 53.5, FOUR, (h) => k[h]); const s = [t.accent, t.stress, t.heart, t.energy]; for (let i = 1, q = 0; i < 12; i++) if (i % 3) { g.fillStyle = s[q++ % 4]; disc(g, 3.3, ...at(i / 12 * TAU, 60)); } },
    hands: (t) => ({ hour: rod(11, 35, 5, t.ink), minute: rod(7.6, 58, 4, t.ink), second: `<circle cy="-70" r="3.4" fill="${t.spark}"/>`, hub: hub(7.6, t.spark, 2.8, t.ground) }) },

  { id: 'disco', name: 'Disco', bars: { n: 72, w: 0.74, blocks: 4 }, mark: 'line',
    plate(g, t) { g.lineWidth = 0.55; g.strokeStyle = t.accent; for (const r of [74, 71.6, 69.2]) ring(g, r); if (t.isDark) { g.shadowColor = t.accent; g.shadowBlur = 20 * (g.k ?? 1); } numerals(g, 'disco', 23, 51, FOUR, t.isDark ? mix(t.accent, '#FFFFFF', 0.3) : t.accent); g.shadowBlur = 0; g.lineCap = 'round'; g.strokeStyle = t.ink2; g.lineWidth = 0.8; for (let i = 0; i < 12; i++) if (i % 3) for (const d of [-0.042, 0, 0.042]) spoke(g, i / 12 * TAU + d, 64, 52); },
    hands: (t) => { const trio = (l, w, k) => [-w, 0, w].map((x) => `<path d="M${x} 6V${-l + Math.abs(x) * 1.3}" stroke="${k}" stroke-width="1.15" stroke-linecap="round" fill="none"/>`).join(''); return { hour: trio(38, 3.1, t.ink), minute: trio(63, 2.3, t.ink), second: rod(0.9, 65, 13, t.spark), hub: hub(5.6, t.ground) + `<circle r="5" fill="none" stroke="${t.ink}" stroke-width="1.1"/>` + hub(2, t.spark) }; } },

  { id: 'wheel', name: 'Wheel', wheel: true, bars: { n: 144, w: 0.52 }, mark: 'line', plate() {}, hands: () => null },
];
export const face = (id) => faces.find((f) => f.id === id);
