// One made-up but coherent week: a person near the mountains, 16 to 22 December.
// Everything is worked out from the events below, so the numbers on every screen agree with each other.
import { ROUTE } from './route.js';

export const STEP = 5;                       // minutes between samples
export const DAY = 1440;
export const NOW = 6 * DAY + 16 * 60 + 12;   // Tuesday 22 December, 4:12 PM
export const END = 7 * DAY + 9 * 60;         // the timeline shows a little of tomorrow
export const N = Math.floor(NOW / STEP) + 1;
export const RISE = 7 * 60 + 37, SET = 17 * 60 + 24;
export const DAYS = [16, 17, 18, 19, 20, 21, 22, 23].map((n, i) => ({ n, short: ['Wed', 'Thu', 'Fri', 'Sat', 'Sun', 'Mon', 'Tue', 'Wed'][i], long: ['Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', 'Monday', 'Tuesday', 'Wednesday'][i] }));

const at = (d, h, m = 0) => (d - 16) * DAY + h * 60 + m;
let seed = 7; const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };

export const NIGHTS = [
  { a: at(15, 22, 50), b: at(16, 6, 20), score: 79 }, { a: at(16, 23, 5), b: at(17, 6, 25), score: 76 }, { a: at(17, 22, 58), b: at(18, 6, 31), score: 81 },
  { a: at(18, 22, 40), b: at(19, 6, 5), score: 83 }, { a: at(19, 23, 55), b: at(20, 7, 20), score: 61 }, { a: at(20, 22, 20), b: at(21, 6, 40), score: 84 }, { a: at(21, 22, 12), b: at(22, 6, 18), score: 86 },
];
// stage: 0 awake, 1 light, 2 dreaming (REM), 3 deep
NIGHTS.forEach((n, k) => {
  const s = []; let t = n.a; const poor = n.score < 70; let c = 0;
  const add = (stage, m) => { m = Math.round(m); if (t + m > n.b) m = n.b - t; if (m > 0) { s.push({ stage, a: t, b: t + m }); t += m; } };
  add(1, 16 + rnd() * 6);
  while (t < n.b - 24) { const deep = (poor ? 14 : 34) - c * (poor ? 4 : 8) + rnd() * 7; if (deep > 6) add(3, deep); add(1, 24 + rnd() * 14 + c * 3); add(2, 9 + c * 6 + rnd() * 6); if (rnd() < (poor ? 0.95 : 0.4)) add(0, (poor ? 9 : 3) + rnd() * 4); add(1, 8 + rnd() * 9); c++; }
  add(1, 999); n.stages = s; n.day = k;
  n.sum = [0, 1, 2, 3].map((g) => s.filter((x) => x.stage === g).reduce((q, x) => q + x.b - x.a, 0)); n.asleep = n.b - n.a - n.sum[0]; n.hrv = [58, 55, 61, 63, 49, 62, 64][k]; n.breath = [13.9, 14.1, 13.7, 13.5, 14.8, 13.7, 13.6][k]; n.oxygen = [95, 94, 95, 96, 93, 95, 95][k]; n.skin = ['+0.1', '+0.3', '0.0', '-0.1', '+0.9', '+0.1', '+0.2'][k];
});
export const STAGE = ['Awake', 'Light sleep', 'REM sleep', 'Deep sleep'];

export const ACTS = [
  { id: 'walnut', kind: 'Hike', icon: 'mountain', name: 'Walnut Creek loop', a: at(22, 8, 52), b: at(22, 14, 31), mi: 11.1, gain: 2620, hr: 121, max: 163, cal: 1890, load: 214, steps: 24310 },
  { id: 'walk', kind: 'Walk', icon: 'footprints', name: 'Evening walk', a: at(21, 17, 10), b: at(21, 17, 50), mi: 2.1, gain: 90, hr: 98, max: 117, cal: 168, load: 22, steps: 4460 },
  { id: 'thistle', kind: 'Hike', icon: 'mountain', name: 'Thistle Gap', a: at(19, 9, 20), b: at(19, 13, 5), mi: 7.2, gain: 1740, hr: 118, max: 158, cal: 1240, load: 139, steps: 15800 },
  { id: 'run', kind: 'Run', icon: 'activity', name: 'Lunch run', a: at(18, 12, 10), b: at(18, 12, 46), mi: 3.6, gain: 110, hr: 149, max: 171, cal: 372, load: 88, steps: 5940 },
  { id: 'lift', kind: 'Strength', icon: 'dumbbell', name: 'Strength', a: at(16, 17, 35), b: at(16, 18, 15), hr: 109, max: 141, cal: 236, load: 31, steps: 620 },
];
export const HIKE = ACTS[0];
export const EARLIER = [
  { id: 'deep', kind: 'Hike', icon: 'mountain', name: 'Dove Creek loop', a: at(13, 9, 40), b: at(13, 12, 25), mi: 4.9, gain: 980, hr: 116, max: 149, cal: 910, load: 96 },
  { id: 'river', kind: 'Run', icon: 'activity', name: 'River run', a: at(10, 17, 5), b: at(10, 17, 46), mi: 4.1, gain: 130, hr: 146, max: 168, cal: 421, load: 84 },
  { id: 'newton', kind: 'Hike', icon: 'mountain', name: 'Newton Bald', a: at(6, 8, 30), b: at(6, 14, 10), mi: 10.7, gain: 2910, hr: 124, max: 165, cal: 1950, load: 221 },
];

const bump = (t, a, b, soft = 12) => 1 / (1 + Math.exp((a - t) / soft)) - 1 / (1 + Math.exp((b - t) / soft));
export const S = { hr: new Float32Array(N), en: new Float32Array(N), st: new Float32Array(N), sun: new Float32Array(N), steps: new Float32Array(N), floors: new Float32Array(N), cal: new Float32Array(N), act: new Float32Array(N), stage: new Int8Array(N).fill(-1) };
const P = ROUTE.pts;
// three proper stops on the hike: a drink, lunch at the shelter, and boots off at the creek
const STOPS = [[at(22, 9, 58), 10], [at(22, 11, 28), 32], [at(22, 13, 12), 12]]; const resting = (t) => STOPS.some(([a, m]) => t >= a && t < a + m); const clampHr = (v, t) => (resting(t) ? 88 : v < 100 ? 100 + (v - 100) * 0.25 : Math.min(162, v));
export const hikeAt = (t) => { let still = 0; let all = 0; for (const [a, m] of STOPS) { all += m; still += Math.max(0, Math.min(m, t - a)); } const f = Math.max(0, Math.min(1, (t - HIKE.a - still) / (HIKE.b - HIKE.a - all))); const g = f < 0.5 ? f - 0.012 * Math.sin(f * 4 * Math.PI) : f + 0.02 * Math.sin((f - 0.5) * 4 * Math.PI); return Math.max(0, Math.min(1, g)) * (P.length - 1); };
const eleAt = (q) => { const i = Math.min(P.length - 2, Math.floor(q)); return P[i][2] + (P[i + 1][2] - P[i][2]) * (q - i); };

{ // the body, five minutes at a time
  let hr = 54, en = 62, wob = 0, cSteps = 0, cFl = 0, cCal = 0, cAct = 0;
  for (let i = 0; i < N; i++) {
    const t = i * STEP; const m = t % DAY; const h = m / 60; const d = Math.floor(t / DAY); if (m === 0) { cSteps = cFl = cCal = 0; } if (m === 0 && d === 5) cAct = 0;
    wob = wob * 0.7 + (rnd() - 0.5) * 9; const n = NIGHTS.find((x) => t >= x.a && t < x.b); const e = ACTS.find((x) => t >= x.a && t < x.b);
    let want, stress, step = 0, floor = 0, sun = 0, active = 0, drain; const work = d < 3 && h > 8.6 && h < 17 ? 1 : 0; const light = Math.max(0, Math.sin(Math.PI * (m - RISE) / (SET - RISE)));
    if (n) { const g = n.stages.find((x) => t < x.b)?.stage ?? 1; S.stage[i] = g; const poor = n.score < 70; want = [62, 53, 56, 48][g] + (poor ? 6 : 0) - 3 * bump(t, n.a + 90, n.b - 60, 60) + wob * 0.28; stress = [30, 15, 19, 8][g] + (poor ? 14 : 0) + wob * 0.6; drain = -(poor ? 0.42 : 0.74) * (g === 3 ? 1.25 : g === 0 ? 0 : 0.95); }
    else if (e) {
      if (e.id === 'walnut') { const q = hikeAt(t); const slope = (eleAt(Math.min(P.length - 1, q + 7)) - eleAt(q)) / 7; want = clampHr(114 + slope * 2.6 + wob * 1.5 + 5 * Math.sin(t / 23), t); sun = light * (62 + rnd() * 38) * (h > 11.4 && h < 12.4 ? 1 : 0.8); floor = Math.max(0, eleAt(Math.min(P.length - 1, hikeAt(t + STEP))) - eleAt(q)) / 10; }
      else { want = e.hr + 14 * bump(t, e.a + 9, e.b - 3, 5) - 6 + wob * 1.3; sun = light * (e.kind === 'Strength' ? 4 : 55 + rnd() * 30); floor = (e.gain ?? 0) / 10 / ((e.b - e.a) / STEP); }
      stress = 26; step = e.id === 'walnut' ? (resting(t) ? 14 : 418 + rnd() * 70 - (want - 114) * 1.6) : e.steps / ((e.b - e.a) / STEP) * (0.85 + rnd() * 0.3); active = e.kind === 'Strength' ? 3 : want > 128 ? 8 : 5; drain = 0.18 + Math.max(0, want - 80) * 0.0142;
    } else {
      const morning = bump(t, d * DAY + 6.6 * 60, d * DAY + 8.6 * 60, 14); const late = h > 20.5 || h < 5; const after = ACTS.find((x) => t >= x.b && t < x.b + 150);
      want = 66 + work * 7 + morning * 9 - (late ? 7 : 0) + (after ? 15 * Math.exp(-(t - after.b) / 55) : 0) + wob; stress = 28 + work * 21 * (0.6 + 0.4 * Math.sin(t / 47)) + (late ? -9 : 0) + (d === 3 && h > 19 ? 22 : 0) + wob * 1.8 + (after ? 8 : 0);
      const busy = Math.max(0, Math.sin(t / 61) + 0.25 * Math.sin(t / 17)); step = (late ? 14 : 86) * busy * (0.5 + rnd()) + (morning > 0.4 ? 40 : 0); floor = rnd() < 0.02 ? 1 : 0; sun = light * (3 + rnd() * 7 + (h > 12 && h < 13 && work ? 22 : 0)); drain = 0.235 + work * 0.07 + Math.max(0, stress - 35) * 0.004; if (after) drain *= 0.75;
    }
    hr += (want - hr) * (e ? 0.62 : n ? 0.3 : 0.45); en = Math.max(6, Math.min(97, en - drain)); cSteps += step; cFl += floor; cAct += active; cCal += 6.1 + (e ? (e.cal / ((e.b - e.a) / STEP)) : step * 0.036);
    S.hr[i] = hr; S.en[i] = en; S.st[i] = Math.max(4, Math.min(88, stress)); S.sun[i] = Math.min(100, sun); S.steps[i] = cSteps; S.floors[i] = cFl; S.cal[i] = cCal; S.act[i] = cAct;
  }
}
export const idx = (t) => Math.max(0, Math.min(N - 1, Math.floor(t / STEP + 1e-6)));
const lerp = (a, t) => { const x = Math.max(0, Math.min(N - 1, t / STEP)); const i = Math.min(N - 2, Math.floor(x)); return a[i] + (a[i + 1] - a[i]) * (x - i); };
export const hrAt = (t) => lerp(S.hr, t);
export const actAt = (t) => ACTS.find((x) => t >= x.a && t < x.b);

export function moment(t) { // what is known about this moment, or nothing
  const g = S.stage[idx(t)]; if (g >= 0) return STAGE[g]; const e = actAt(t); if (e) return { Hike: 'Hiking', Run: 'Running', Walk: 'Walking' }[e.kind] ?? e.kind; const m = t % DAY; return Math.abs(m - RISE) < 5 ? 'Sunrise' : Math.abs(m - SET) < 5 ? 'Sunset' : '';
}
// The usual range is his last 28 days; `usual` is where the band sits, `lo` and `hi` the ends of the scale.
export const BODY = [
  { id: 'rest', name: 'Resting heart rate', unit: 'bpm', v: 48, usual: [46, 53], lo: 40, hi: 64, icon: 'heart' },
  { id: 'hrv', can: 'hrv', name: 'HRV', unit: 'ms', v: 64, usual: [52, 71], lo: 30, hi: 95, icon: 'heart-pulse' },
  { id: 'breath', can: 'breath', name: 'Breathing', unit: 'breaths/min', v: 13.6, usual: [12.6, 14.8], lo: 10, hi: 19, icon: 'wind' },
  { id: 'spo2', can: 'oxygen', name: 'Blood oxygen', unit: '%', v: 95, usual: [94, 97], lo: 88, hi: 100, icon: 'droplets' },
];
export const TRAIN = { ready: 38, recover: 34, vo2: [45, 45, 46, 46, 46, 47, 47, 48, 47, 48, 48, 49], load: 512, band: [320, 560], weeks: [286, 341, 305, 392, 418, 377, 446, 512] };
// Battery: charged on 2 December. `light` is how much light its solar cell saw that day, 0 to 1: the watch gives no charge for it.
export const BATTERY = (() => { const past = [100]; const S0 = [.5, .3, .9, 1.7, 1.2, .4, .3, .6, .2, .5, 1.8, 1.4, .4, .3, .5, .4, .7, 1.9, .5, .4, 2.1]; for (let i = 1; i <= 20; i++) past.push(past[i - 1] - 3.57 + S0[i] * 1.25); const next = [past[20]]; while (next.at(-1) > 2) next.push(next.at(-1) - 2.62); return { past, light: S0.map((x) => x / 2.1), next, now: Math.round(past[20]), days: next.length - 1, use: 3.6 }; })();

export const clock = (t, ap = true) => { let m = ((Math.round(t) % DAY) + DAY) % DAY; const h = Math.floor(m / 60); m %= 60; return `${h % 12 || 12}:${String(m).padStart(2, '0')}${ap ? (h < 12 ? ' AM' : ' PM') : ''}`; };
export const dur = (m) => { m = Math.round(m); return m < 60 ? `${m}\u00a0min` : `${Math.floor(m / 60)}\u00a0h\u00a0${m % 60}\u00a0m`; };
export const num = (n) => Math.round(n).toLocaleString('en-US');
export const dayName = (d) => (d === 6 ? 'Today' : d === 5 ? 'Yesterday' : d < 0 ? `Dec ${16 + d}` : DAYS[d].long);
