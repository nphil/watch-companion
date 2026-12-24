// Activities belong to the same family as the ring: a week of circles sized by effort, the chosen day's activity as a
// ring, and one page per activity where the finger goes round that ring. A route puts its map inside the ring.
import { h, ic, drag, clamp, put, page, scroller, pullToSync, swap, buzz, line } from './ui.js';
import * as D from './data.js';
import { now } from './state.js';
import { map, hike } from './art.js';
import { can, from, mine } from './watches.js';

const TAU = Math.PI * 2; const Q0 = hike.n * 0.415; const isRoute = (a) => a.id === 'walnut';
const heartAt = (a, m) => (a.a >= 0 ? D.hrAt(a.a + m) + (a.kind === 'Strength' ? 13 * Math.max(-0.7, Math.sin(m * 1.25)) : 5 * Math.sin(m * 0.9) * Math.sin(m * 0.31)) : a.hr + 9 * Math.sin(m / 17) + 5 * Math.sin(m * 0.7)) - 22 * Math.exp(-m / 3);
const ZONES = [['Easy', 0, 'quiet'], ['Steady', 112, 'steady'], ['Hard', 128, 'hard'], ['Very hard', 148, 'heart']]; const effort = (b) => ZONES.findLastIndex((z) => b >= z[1]); // the ring and the card below it read the same four
export const zones = (z) => { const s = z.reduce((q, x) => q + x[1], 0); return `<div class="zn">${z.map(([, v, c]) => `<i style="flex:${v / s};background:var(--${c})"></i>`).join('')}</div><div class="znl">${z.map(([n, v, c]) => `<span><i style="background:var(--${c})"></i>${n}<b>${D.dur(v)}</b></span>`).join('')}</div>`; };
const pace = (m) => `${Math.floor(m)}:${String(Math.round(m % 1 * 60)).padStart(2, '0')}`;
const zonesOf = (a) => { const n = [0, 0, 0, 0]; for (let m = 0; m < a.b - a.a; m++) n[effort(isRoute(a) ? D.hrAt(a.a + m) : heartAt(a, m))]++; return ZONES.map(([name, , c], i) => [name, n[i], c]).filter((z) => z[1]); };

// The ring of one activity. Along the way (miles, or minutes when there is no route) runs clockwise. Bar length is height
// on a route and heart rate without one; bar colour is effort. `live` leaves room for the round window and takes the finger.
function activityRing(a, S, { live = true } = {}) {
  const route = isRoute(a); const R = S / 2; const deep = live ? 40 : route ? 20 : 34; const inn = R - deep - 6; const N = live ? 144 : 96; const from = live ? 0.98 : 0; const to = live ? 6.02 : TAU; const miles = hike.pts.at(-1)[3]; const mins = a.b - a.a;
  const el = h(`<div class="act-ring" style="width:${S}px;height:${S}px">${route ? '<div class="disc-map"></div>' : `<div class="heart-in"><span class="hi">${ic(a.icon)}</span><b></b><small></small></div>`}</div>`);
  const at = (mi) => { let lo = 0; let hi = hike.n; while (hi - lo > 1) { const c = (lo + hi) >> 1; if (hike.pts[c][3] < mi) lo = c; else hi = c; } return lo + (mi - hike.pts[lo][3]) / (hike.pts[hi][3] - hike.pts[lo][3] || 1); };
  const d = ZONES.map(() => ''); for (let i = 0; i < N; i++) { const f = (i + 0.5) / N; const w = from + f * (to - from); const s = Math.sin(w); const c = -Math.cos(w); const q = route ? at(f * miles) : 0; const b = route ? hike.hr(q) : heartAt(a, f * mins); const len = 2 + clamp(route ? (hike.along(q)[2] - 1650) / 2550 : (b - 55) / 120, 0, 1) * (deep - 4); d[effort(b)] += `M${(R + s * inn).toFixed(1)} ${(R + c * inn).toFixed(1)}L${(R + s * (inn + len)).toFixed(1)} ${(R + c * (inn + len)).toFixed(1)}`; }
  let m; if (route) { m = map({ pad: live ? [26, 20, 26, 20] : [16, 12, 16, 12], places: false, zoom: 2 }); const box = el.firstElementChild; box.style.inset = `${deep + 14}px`; box.append(m.el); m.set(Q0, false); }
  else { put(el.querySelector('b'), String(a.hr)); put(el.querySelector('small'), 'avg bpm'); }
  el.append(h(`<svg viewBox="0 0 ${S} ${S}" width="${S}" height="${S}" aria-hidden="true">${ZONES.map((z, i) => `<path d="${d[i]}" stroke="var(--${z[2]})" stroke-width="${live ? 4 : route ? 2.6 : 3.6}" stroke-linecap="round" fill="none"/>`).join('')}</svg>`)); if (!live) return { el };

  const hand = h(`<i class="hand"><b style="height:${deep + 18}px"></b></i>`); const win = h('<div class="value small"><b></b><span>bpm</span></div>'); const r0 = R * 0.62; const hit = h(`<div class="hit" data-x data-y role="slider" tabindex="0" aria-label="Move along the activity" aria-valuemin="0" aria-valuemax="100" style="clip-path:path(evenodd,'M0 0H${S}V${S}H0ZM${R - r0} ${R}a${r0} ${r0} 0 1 0 ${2 * r0} 0a${r0} ${r0} 0 1 0 ${-2 * r0} 0')"></div>`); el.append(hand, win, hit);
  const api = { el, f: 0, on: false, change: null }; const bpm = () => Math.round(route ? hike.hr(at(api.f * miles)) : heartAt(a, api.f * mins));
  const tell = () => { put(win.firstElementChild, String(bpm())); const t = route ? hike.timeAt(at(api.f * miles)) : a.a + api.f * mins; api.change?.({ on: api.on, t, bpm: bpm(), mi: route ? api.f * miles : a.mi ? a.mi * api.f : 0, ft: route ? hike.along(at(api.f * miles))[2] : 0 }); clearTimeout(api.say); api.say = setTimeout(() => { hit.setAttribute('aria-valuenow', Math.round(api.f * 100)); hit.setAttribute('aria-valuetext', `${route ? `${(api.f * miles).toFixed(1)} miles, ${D.num(hike.along(at(api.f * miles))[2])} feet` : D.dur(api.f * mins)}, heart ${bpm()}`); }, 90); };
  api.set = (f) => { api.f = clamp(f, 0, 1); hand.style.transform = `rotate(${(from + api.f * (to - from)).toFixed(4)}rad)`; m?.at(at(api.f * miles)); tell(); }; api.hold = (v, still) => { api.on = v; el.classList.toggle('held', v); if (m) { if (still) m.set(at(api.f * miles), v); else m.lean(v); } tell(); };
  const go = (x, y) => { const r = el.getBoundingClientRect(); let w = Math.atan2(y - r.top - R, x - r.left - R) + Math.PI / 2; if (w < 0) w += TAU; if (w < from && api.f > 0.6) w = to; api.set((w - from) / (to - from)); };
  drag(hit, { axis: 'xy', slop: 4, start: ({ e }) => { clearTimeout(el.t); api.hold(true); go(e.clientX, e.clientY); return true; }, move: ({ x, y }) => go(x, y), end: () => api.hold(false), tap: ({ x, y }) => { api.hold(true); go(x, y); clearTimeout(el.t); el.t = setTimeout(() => api.hold(false), 1800); } });
  hit.addEventListener('keydown', (e) => { const k = { ArrowRight: 0.02, ArrowUp: 0.02, ArrowLeft: -0.02, ArrowDown: -0.02 }[e.key]; if (k) { e.preventDefault(); api.on = true; api.set(api.f + k); } }); hit.addEventListener('blur', () => api.on && api.hold(false));
  api.set(route ? hike.along(Q0)[3] / miles : 0.5); return api;
}

export function activityPage(app, a) {
  const route = isRoute(a); const S = Math.round(Math.min(app.screen.clientWidth - 24, app.screen.clientHeight * 0.47)); const mins = a.b - a.a; const day = D.dayName(Math.floor(a.a / D.DAY));
  const facts = [a.mi && ['gauge', a.kind === 'Run' ? 'Avg pace' : 'Avg speed', a.kind === 'Run' ? `${pace(mins / a.mi)} /mi` : `${(a.mi / (mins / 60)).toFixed(1)} mph`], route && ['heart', 'Avg heart rate', `${a.hr} bpm`], a.mi && ['heart-pulse', 'Max heart rate', `${a.max} bpm`], route && ['flame', 'Calories', D.num(a.cal)], mine.many && ['watch', 'Watch', from.day]].filter(Boolean);
  const p = page({ title: a.name, big: false, body: `<div class="ring-box"></div><div class="act-h"><h1 class="big">${a.name}</h1><p class="dim"></p><dl class="tri">${'<div><dd></dd><dt></dt></div>'.repeat(3)}</dl></div><h2>Heart rate zones</h2><div class="zones">${zones(zonesOf(a))}</div>${facts.length ? `<div class="list">${facts.map(([i, n, v]) => line(i, n, v)).join('')}</div>` : ''}` });
  const ring = activityRing(a, S); p.querySelector('.ring-box').append(ring.el); const dd = [...p.querySelectorAll('.tri dd')]; const dt = [...p.querySelectorAll('.tri dt')]; const sub = p.querySelector('.act-h p'); const mid = ring.el.querySelector('.heart-in');
  const whole = route ? [[`${a.mi.toFixed(1)} mi`, 'Distance'], [`${D.num(a.gain)} ft`, 'Climb'], [D.dur(mins), 'Time']] : [a.mi ? [`${a.mi.toFixed(1)} mi`, 'Distance'] : [D.dur(mins), 'Time'], a.mi ? [D.dur(mins), 'Time'] : [`${a.max} bpm`, 'Max heart rate'], [D.num(a.cal), 'Calories']];
  ring.change = (x) => { const so = D.dur(Math.max(1, x.t - a.a)); const f = (x.t - a.a) / mins; put(sub, x.on ? D.clock(x.t) : `${day}, ${D.clock(a.a)} to ${D.clock(a.b)}`);
    const v = !x.on ? whole : route ? [[`${x.mi.toFixed(1)} mi`, 'Distance'], [`${D.num(x.ft)} ft`, 'Elevation'], [so, 'Time']] : [a.mi ? [`${x.mi.toFixed(1)} mi`, 'Distance'] : [so, 'Time'], a.mi ? [so, 'Time'] : [`${x.bpm} bpm`, 'Heart rate'], [D.num(a.cal * f), 'Calories']]; v.forEach(([n, w], i) => { put(dd[i], n); put(dt[i], w); }); if (mid) { put(mid.querySelector('b'), String(x.on ? x.bpm : a.hr)); put(mid.querySelector('small'), x.on ? 'bpm' : 'avg bpm'); } };
  ring.hold(false, true); p.scrub = (q) => { ring.set(hike.along(q)[3] / hike.pts.at(-1)[3]); ring.hold(true, true); }; p.dataset.title = S + 20; p.mounted = () => scroller(p); return p;
}

const row = (a) => `<button class="row act" data-act="${a.id}"><span class="aic">${ic(a.icon)}</span><span class="t"><b>${a.name}</b><small>${D.dayName(Math.floor(a.a / D.DAY))}</small></span><span class="v"><b>${a.mi ? `${a.mi.toFixed(1)} mi` : D.dur(a.b - a.a)}</b><small>${a.mi ? D.dur(a.b - a.a) : `${a.hr} bpm`}</small></span>${ic('chevron-right', 'ch')}</button>`;
export function activities(app) {
  if (now.id === 'fresh') { const e = page({ title: 'Activities', back: false, body: `<div class="none">${ic('footprints')}<h2>No activities</h2></div>` }); e.mounted = () => { scroller(e); pullToSync(e, app); }; return e; }
  const p = page({ title: 'Activities', back: false, body: `<div class="week" role="tablist"></div><div class="week-b"></div>${can('load') ? `<div class="list gap20">${line('gauge', 'Recovery', `${D.TRAIN.recover} h`, { go: 'training' })}</div>` : ''}<h2>Earlier</h2><div class="list">${D.EARLIER.map(row).join('')}</div>` });
  const week = p.querySelector('.week'); const box = p.querySelector('.week-b'); const on = (d) => D.ACTS.find((a) => Math.floor(a.a / D.DAY) === d); let at = 6; const S = Math.round(Math.min(app.screen.clientWidth - 32, app.screen.clientHeight * 0.4));
  week.innerHTML = D.DAYS.slice(0, 7).map((d, i) => { const a = on(i); const z = a ? 16 + Math.sqrt(a.load / 214) * 28 : 6; return `<button role="tab" data-d="${i}" aria-selected="${i === at}" ${a ? '' : 'disabled'} aria-label="${d.long}${a ? `, ${a.name}` : ', rest'}"><i style="width:${z}px;height:${z}px"></i><span>${d.short}</span></button>`; }).join('');
  const one = () => { const a = on(at); const el = h(`<button class="hero tap" data-act="${a.id}"><span></span><b class="big">${a.name}</b><span class="dim">${D.dayName(at)}, ${a.mi ? `${a.mi} mi, ` : ''}${D.dur(a.b - a.a)}</span></button>`); el.firstElementChild.append(activityRing(a, S, { live: false }).el); return el; };
  week.addEventListener('click', (e) => { const b = e.target.closest('button'); if (!b || b.disabled || +b.dataset.d === at) return; const was = at; at = +b.dataset.d; week.querySelectorAll('button').forEach((x) => x.setAttribute('aria-selected', x === b)); buzz(); swap(box, one, Math.sign(at - was)); });
  p.addEventListener('click', (e) => { const a = e.target.closest('[data-act]'); if (a) app.push(activityPage(app, [...D.ACTS, ...D.EARLIER].find((x) => x.id === a.dataset.act))); if (e.target.closest('[data-go=training]')) app.push(trainingPage()); }); p.mounted = () => { box.append(one()); scroller(p); pullToSync(p, app); }; return p;
}

// One value a month, joined to a line that ends in a dot: where it went over the year.
const course = (v, H = 76) => { const lo = Math.min(...v) - 1; const hi = Math.max(...v) + 1; const at = (x, i) => [i / (v.length - 1) * 100, (1 - (x - lo) / (hi - lo)) * 100]; const [ex, ey] = at(v.at(-1), v.length - 1); return `<div class="crs" style="height:${H}px"><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true"><path d="M${v.map((x, i) => at(x, i).map((q) => q.toFixed(1)).join(' ')).join('L')}" fill="none" stroke="var(--accent)" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round" vector-effect="non-scaling-stroke"/></svg><i style="left:${ex}%;top:${ey}%"></i></div>`; };
export function trainingPage() {
  const T = D.TRAIN; const m = 640; const H = 132; const ready = D.NOW + T.recover * 60; const part = (n, v, pic) => `<div class="panel tr"><span class="ph2"><h2>${n}</h2><b>${v}</b></span>${pic}</div>`;
  const p = page({ title: 'Training', body: `${part('Recovery', `${T.recover} h`, `<span class="wb"><i style="transform:scaleX(${T.ready / 100})"></i></span><span class="ends cap"><i>Now</i><i>Thu ${D.clock(Math.round(ready / 60) * 60).replace(':00', '')}</i></span>`)}
  ${part('Training load', T.load, `<div class="ld" style="height:${H}px"><i class="band" style="top:${H - T.band[1] / m * H}px;height:${(T.band[1] - T.band[0]) / m * H}px"></i>${T.weeks.map((v, i) => `<b class="${i === 7 ? 'now' : ''}" style="height:${v / m * H}px"></b>`).join('')}</div><span class="ends cap"><i>8 weeks ago</i><i class="kb"><u></u>Optimal</i><i>This week</i></span>`)}
  ${part('VO2 max', T.vo2.at(-1), `${course(T.vo2)}<span class="ends cap"><i>Jan</i><i>Dec</i></span>`)}` }); p.mounted = () => scroller(p); return p;
}
