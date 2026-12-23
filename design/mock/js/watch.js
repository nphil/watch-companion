// Watch: the battery on top, two things to do right now, where the data goes, and every setting in one plain list.
import { h, ic, Spring, drag, clamp, put, page, scroller, pullToSync, sw, switches, buzz, still, line } from './ui.js';
import * as D from './data.js';
import { now } from './state.js';
import { path } from './art.js';
import { can, mine } from './watches.js';
import { alarmsPage, facePage, choosePage, screensPage, listPage, value } from './settings.js';
import { pairing } from './pairing.js';

const ROWS = [['alarm-clock', 'Alarms'], ['watch', 'Watch face'], ['rows-3', 'Glances', 'glances'], ['panels-top-left', 'Data screens', 'screens'], ['volume-2', 'Sounds', 'sound'], ['lamp', 'Backlight', 'light'], ['sliders-horizontal', 'System', 'system']];
const list = (...x) => { const [a, ...b] = x.filter(Boolean); return [a, ...b.map((w) => w.toLowerCase())].join(', '); };
// The two places the data goes to. The clock shows only while something waits.
const sentAt = () => D.clock(now.last - 2);
const home = { get waiting() { return now.id === 'nohome'; }, get say() { return home.waiting ? 'Not connected' : sentAt(); } };

// The charge as a ring.
function batteryRing(B) { const r = 42; const C = 2 * Math.PI * r; return `<svg viewBox="0 0 104 104" width="104" height="104" aria-hidden="true"><circle cx="52" cy="52" r="${r}" fill="none" stroke="var(--panel-2)" stroke-width="12"/><circle cx="52" cy="52" r="${r}" fill="none" stroke="var(--energy)" stroke-width="12" stroke-linecap="round" stroke-dasharray="${(C * B.now / 100).toFixed(1)} ${C.toFixed(1)}" transform="rotate(-90 52 52)"/></svg>`; }

export function watch(app) {
  const w = mine.one; const B = w.battery; const able = (x) => !x || w.can.includes(x);
  const say = () => ({ away: 'Not connected', syncing: 'Syncing' })[now.id] ?? ''; const known = now.id !== 'fresh'; // the days come from our own record of the charge, which the first days do not have
  const head = `<span class="bat-r">${batteryRing(B)}<b>${B.now}%</b></span>${known ? `<span class="bat-t"><span class="big">${B.days} days left</span><span class="dim">${say()}</span></span>` : ''}`;
  const sync = () => line('house', 'Home Assistant', home.say, { go: 'home', end: home.waiting ? ic('clock', 'wait') : '' }) + line('heart-pulse', 'Apple Health', D.clock(now.last - 3), { go: 'health' }); const set = () => ROWS.filter((x) => able(x[2])).map(([i, n]) => line(i, n, value(n), { go: n })).join('');
  const p = page({ title: w.name, back: false, body: `${!known ? `<div class="bat-h solo">${head}</div>` : `<button class="bat-h tap" data-go="battery">${head}${ic('chevron-right', 'ch')}</button>`}<div class="do"></div><h2>Sync</h2><div class="list l-sync">${sync()}</div><h2>Settings</h2><div class="list l-set">${set()}</div><div class="list">${line('download', 'Software', w.software)}${mine.many ? '' : `<button class="row" data-go="pair">${ic('plus')}<span class="t">Add watch</span></button>`}</div>` });
  if (mine.many) { const t = h(`<button class="which tap" aria-label="${w.name}. Choose a watch"><h1 class="big">${w.name}</h1>${ic('chevron-down')}</button>`); p.querySelector('h1').replaceWith(t); t.addEventListener('click', () => choose(app, p)); }
  if (able('find')) p.querySelector('.do').replaceWith(findWatch(app)); else p.querySelector('.do').remove(); const pages = { battery: batteryPage, home: homePage, health: healthPage, Alarms: alarmsPage, 'Watch face': facePage, 'Data screens': screensPage, Glances: (x) => choosePage(x, 'Glances') };
  p.addEventListener('click', (e) => { const g = e.target.closest('[data-go]')?.dataset.go; if (!g) return; if (g === 'pair') pairing(app); else app.push(pages[g] ? pages[g](app) : listPage(app, g)); });
  p.shown = () => { if (known) put(p.querySelector('.bat-t .dim'), say()); p.querySelector('.l-sync').innerHTML = sync(); p.querySelector('.l-set').innerHTML = set(); }; p.refresh = p.shown; p.mounted = () => { scroller(p); pullToSync(p, app); }; return p;
}

// More than one watch: the title opens this. The page below is then about the chosen one.
function choose(app, p) {
  const b = h(`<div class="pickl">${mine.all.map((w, i) => `<button class="row" data-i="${i}" aria-pressed="${i === mine.at}">${ic('watch')}<span class="t">${w.name}</span><span class="v">${w.battery.now}%</span>${ic('check', i === mine.at ? 'ok' : 'ok off')}</button>`).join('')}<button class="row" data-add>${ic('plus')}<span class="t">Add watch</span></button></div>`); const s = app.sheet(b, { title: 'Watches' });
  b.addEventListener('click', (e) => { const r = e.target.closest('button'); if (!r) return; s.end(); if ('add' in r.dataset) { pairing(app); return; } if (+r.dataset.i === mine.at) return; mine.at = +r.dataset.i; const n = watch(app); app.stack.pages[0] = n; p.replaceWith(n); n.mounted(); buzz(); if (!still()) n.animate([{ opacity: 0 }, { opacity: 1 }], 150); });
}

export function batteryPage(app) { // day by day, back to the last charge and on to the day it runs out
  const B = mine.one.battery; const d0 = 23 - B.past.length; const day = (d) => (d > 31 ? `Jan ${d - 31}` : `Dec ${d}`); const p = page({ title: 'Battery', big: false, name: true, body: `<div class="wh"><h1 class="big"><span></span></h1><p class="dim"></p></div><div class="slope"></div><span class="ends cap"><i>Charged ${day(d0)}</i>${B.light ? '<i class="kb sun"><u></u>Solar</i>' : ''}<i>Empty ${day(22 + B.days)}</i></span><div class="list gap20">${line('battery-medium', 'Daily use', `${B.use}%`)}</div>` });
  const t1 = p.querySelector('.wh .big span'); const t2 = p.querySelector('.wh p'); const s = slope(app, B); p.querySelector('.slope').append(s.el); let on = false; const rest = () => { put(t1, `${B.days} days left`); put(t2, `${B.now}%`); };
  s.onMove = (d, v) => { if (!on) return; put(t1, `${v}%`); put(t2, day(22 + d)); }; s.onHold = (v) => { on = v; if (!v) rest(); }; rest(); p.mounted = () => scroller(p); return p;
}

// Home Assistant: is it connected, what is sent there, and what comes back to the watch.
export function homePage(app) {
  const p = page({ title: 'Home Assistant', body: `<div class="list st"></div><h2>Send</h2><div class="list">${[['heart', list('Heart rate', can('energy') && 'Energy', can('stress') && 'Stress')], ['moon', 'Sleep'], ['footprints', list('Steps', can('floors') && 'Floors')], ['route', 'Activities'], ['battery-medium', 'Battery']].map(([i, n]) => toggle(i, n)).join('')}</div>${can('messages') || can('actions') ? `<h2>Receive</h2><div class="list rc"></div>` : ''}` });
  const st = p.querySelector('.st'); const tell = () => { st.innerHTML = home.waiting ? line('cloud-off', 'Not connected', 'Since 8:41 AM') + `<button class="row try">${ic('refresh-cw')}<span class="t">Try again</span></button>` : line('link', 'Connected', sentAt()); }; tell();
  const back = () => { const b = p.querySelector('.rc'); if (b) b.innerHTML = (can('messages') ? toggle('message-square', 'Messages') : '') + (can('actions') ? line('sliders-horizontal', 'Home actions', value('Home actions'), { go: 'actions' }) : ''); }; back(); p.shown = back; switches(p, (b, on) => { OFF[on ? 'delete' : 'add'](b.getAttribute('aria-label')); app.quick(); });
  p.addEventListener('click', (e) => { const b = e.target.closest('.try'); if (b && !b.classList.contains('busy')) { b.classList.add('busy'); put(b.querySelector('.t'), 'Connecting'); buzz(); setTimeout(() => { now.id = ''; tell(); app.stacks.watch?.pages[0].refresh(); }, 1700); } if (e.target.closest('[data-go]')) app.push(choosePage(app, 'Home actions')); }); p.mounted = () => scroller(p); return p;
}
const OFF = new Set(); const toggle = (i, n, key = n) => `<div class="row">${ic(i)}<span class="t">${n}</span>${sw(!OFF.has(key), key)}</div>`; // what he has switched off
export function healthPage(app) {
  const p = page({ title: 'Apple Health', body: `<div class="list">${[['heart', 'Heart rate'], ['moon', 'Sleep'], ['footprints', list('Steps', can('floors') && 'Floors')], ['route', 'Activities'], ['droplets', 'Blood oxygen', 'oxygen'], ['wind', 'Breathing', 'breath']].filter((x) => !x[2] || can(x[2])).map(([i, n]) => toggle(i, n, `${n} to Apple Health`)).join('')}</div>` }); switches(p, (b, on) => { OFF[on ? 'delete' : 'add'](b.getAttribute('aria-label')); }); p.mounted = () => scroller(p); return p;
}

// The charge as a slope that sinks, with how much light its solar cell saw each day under it.
function slope(app, B, H = B.light ? 220 : 190, W = app.screen.clientWidth) {
  const N = B.past.length - 1; const low = B.light ? 46 : 16; const total = N + B.days; const dx = W / total; const y = (v) => 8 + (100 - v) / 100 * (H - 16 - low); const all = [...B.past, ...B.next.slice(1)]; const pts = all.map((v, i) => [i * dx, y(v)]); const pa = pts.slice(0, N + 1); const fu = pts.slice(N); const x0 = N * dx;
  const el = h(`<div class="bat" data-x role="slider" tabindex="0" aria-label="Battery day by day"><svg viewBox="0 0 ${W} ${H}" width="100%" height="${H}" preserveAspectRatio="none" aria-hidden="true"><defs><linearGradient id="gB" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--energy-fill)"/><stop offset="1" stop-color="var(--energy-fill)" stop-opacity=".25"/></linearGradient></defs><path d="${path(pa)}L${x0} ${H - low}L0 ${H - low}Z" fill="url(#gB)"/><path d="${path(pa)}" fill="none" stroke="var(--energy)" stroke-width="2.5"/><path d="${path(fu)}" fill="none" stroke="var(--ink-3)" stroke-width="2.5" stroke-dasharray="1 7" stroke-linecap="round"/>${(B.light ?? []).map((v, i) => (i ? `<rect x="${(i - 0.86) * dx}" y="${H - 6 - Math.max(3, v * 34)}" width="${dx * 0.72}" height="${Math.max(3, v * 34)}" rx="2.5" fill="var(--sun)"/>` : '')).join('')}</svg><i class="pn"></i><i class="pd"></i></div>`);
  const pn = el.querySelector('.pn'); const pd = el.querySelector('.pd'); const api = { el, onMove: null, onHold: null }; let cx = x0; const at = (x) => { cx = clamp(x, 0, W - 1); const f = cx / dx; const i = Math.min(all.length - 2, Math.floor(f)); const v = all[i] + (all[i + 1] - all[i]) * (f - i); pn.style.transform = `translate3d(${cx}px,0,0)`; pd.style.transform = `translate3d(${cx}px,${y(v)}px,0)`; const d = Math.round(f) - N; api.onMove?.(d, Math.round(v)); }; const sp = new Spring(at, x0, 380); let l = 0;
  drag(el, { axis: 'x', slop: 5, start: ({ x0: a, dx: q }) => { l = el.getBoundingClientRect().left; api.onHold?.(true); sp.stop(); at(a + q - l); return true; }, move: ({ x }) => at(x - l), end: () => { sp.x = cx; sp.v = 0; sp.go(x0, { done: () => api.onHold?.(false) }); }, tap: ({ x }) => { l = el.getBoundingClientRect().left; api.onHold?.(true); at(x - l); clearTimeout(el.t); el.t = setTimeout(() => { sp.x = cx; sp.v = 0; sp.go(x0, { done: () => api.onHold?.(false) }); }, 1500); } }); at(x0); api.home = () => at(x0); return api;
}
function findWatch(app) { // the watch rings until touched again, or for 30 seconds
  const far = now.id === 'away'; const b = h(`<button class="btn wide findw tap" aria-pressed="false">${ic('bell')}<span>Find watch</span></button>`); let t = 0; if (far) b.setAttribute('aria-disabled', true);
  const set = (on) => { clearTimeout(t); b.setAttribute('aria-pressed', on); put(b.lastElementChild, on ? 'Stop' : 'Find watch'); b.classList.toggle('ring', on); if (on) t = setTimeout(() => set(false), 30000); };
  b.addEventListener('click', () => { if (far) { app.toast('Watch not connected', 'watch-off'); return; } buzz(); set(b.getAttribute('aria-pressed') !== 'true'); }); return b;
}
