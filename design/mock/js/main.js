// The mock-up's frame: which direction, dark or light, and the address options used for the pictures.
//   ?d=1..3  ?t=dark|light  ?p=page  ?text=2  ?shot=1  ?at=minutes back  ?back=page with the choices
// On a phone the app fills the screen. In a wider window it is a whole iPhone (this page again, with ?shot=1, in a
// frame) scaled to the window's height, so the proportions are always the phone's own.
import { BRAND } from '../brand.js';
import { ic, h, still } from './ui.js';
import { d1 } from './d1.js';
import { d2 } from './d2.js';
import { d3 } from './d3.js';

const q = new URLSearchParams(location.search); const root = document.documentElement; const screen = document.getElementById('screen');
const store = { get: (k) => { try { return localStorage.getItem('mock.' + k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem('mock.' + k, v); } catch { /* private window */ } } };
const DIR = [{ make: d1, name: 'Landscape', say: 'Your day is a view you slide sideways.' }, { make: d2, name: 'Dial', say: 'Your day is a ring you turn.' }, { make: d3, name: 'Trail', say: 'Your day is a path you scroll down.' }];
let dir = +(q.get('d') ?? store.get('d') ?? 1); let theme = q.get('t') ?? store.get('t') ?? 'dark'; let app;
const across = matchMedia('(min-width:500px)'); let view;
const framed = () => { const a = new URLSearchParams(q); a.set('shot', 1); a.set('d', dir); a.set('t', theme); a.delete('back'); return `?${a}`; };
document.title = BRAND.name; if (q.has('shot')) root.dataset.shot = '1'; root.style.setProperty('--ts', q.get('text') ?? 1); if (+q.get('text') > 1.4) root.dataset.big = '1'; // very large text: rows stack

const bars = '<svg viewBox="0 0 19 12"><rect x="0" y="8" width="3.2" height="4" rx="1"/><rect x="5" y="5.5" width="3.2" height="6.5" rx="1"/><rect x="10" y="3" width="3.2" height="9" rx="1"/><rect x="15" y="0" width="3.2" height="12" rx="1"/></svg>';
const wifi = '<svg viewBox="0 0 17 12"><path d="M8.5 2.5c2.3 0 4.4.9 6 2.4l1.1-1.2A10.4 10.4 0 0 0 8.5.8C5.8.8 3.3 1.9 1.4 3.7l1.1 1.2a8.7 8.7 0 0 1 6-2.400Zm0 3.700c1.300 0 2.500.5 3.500 1.400l1.100-1.200a6.700 6.700 0 0 0-9.200 0L5 7.600c1-.9 2.200-1.400 3.500-1.400Zm0 3.600L10.800 8.700a3.300 3.300 0 0 0-4.600 0l2.300 2.500Z"/></svg>';
const batt = '<svg viewBox="0 0 27 12"><rect x=".5" y=".5" width="23" height="11" rx="3.500" fill="none" stroke="currentColor" opacity=".45"/><rect x="2" y="2" width="17" height="8" rx="2.200"/><path d="M25 4v4c.8-.3 1.400-1.100 1.400-2S25.800 4.300 25 4Z" opacity=".5"/></svg>';

function build(first) {
  if (across.matches) { view = document.createElement('iframe'); view.id = 'view'; view.title = 'The app'; view.src = framed(); screen.replaceWith(view); return; }
  screen.replaceChildren(); app?.dispose?.(); app = DIR[dir - 1].make(screen); app.brand = BRAND;
  screen.append(h('<div class="island"></div>'), h(`<div class="status"><b>4:12</b><span>${bars}${wifi}${batt}</span></div>`)); app.go(first ? q.get('p') : null, q);
}
function show(d, t) {
  const other = d !== dir; dir = d; theme = t; store.set('d', d); store.set('t', t); paint();
  if (view) { const inner = view.contentWindow.mock; if (inner) inner.show(d, t); else view.src = framed(); return; }
  if (other) { build(); if (!still()) screen.firstElementChild.animate([{ opacity: 0 }, { opacity: 1 }], 220); }
}
function paint() {
  root.dataset.theme = theme; dispatchEvent(new Event('theme'));
  const moon = theme === 'dark'; const d = (n) => `aria-pressed="${dir === n}" data-d="${n}"`;
  document.getElementById('pick').innerHTML = `<h2>${DIR[dir - 1].name}</h2><p>${DIR[dir - 1].say}</p><div class="pk">${DIR.map((x, i) => `<button ${d(i + 1)}><b>${i + 1}</b>${x.name}</button>`).join('')}</div><div class="pk row"><button data-t="dark" aria-pressed="${moon}">${ic('moon', 'm')}Dark</button><button data-t="light" aria-pressed="${!moon}">${ic('sun', 'm')}Light</button></div><p>Drag, swipe back and pull down like on the phone.</p>${q.has('back') ? `<div class="pk"><button data-back>${ic('chevron-left', 'm')}Back to the choices</button></div>` : ''}`;
  document.getElementById('strip').innerHTML = `<div>${DIR.map((x, i) => `<button ${d(i + 1)} aria-label="Direction ${i + 1}, ${x.name}">${i + 1}</button>`).join('')}</div><div><button data-t="${moon ? 'light' : 'dark'}" aria-label="Switch to ${moon ? 'light' : 'dark'}">${ic(moon ? 'sun' : 'moon')}</button></div>${q.has('back') ? `<div><button data-back aria-label="Back to the choices">${ic('chevron-left')}</button></div>` : ''}`;
}
addEventListener('click', (e) => { const b = e.target.closest('#pick button,#strip button'); if (!b) return; if ('back' in b.dataset) { if (document.referrer.startsWith(q.get('back'))) history.back(); else location.href = q.get('back'); } else show(+(b.dataset.d ?? dir), b.dataset.t ?? theme); });
across.addEventListener('change', () => location.reload());
const fit = () => root.style.setProperty('--k', Math.min(1, (innerHeight - 48) / 874)); fit(); addEventListener('resize', fit);
addEventListener('contextmenu', (e) => e.target.closest('#screen') && e.preventDefault());
await document.fonts.ready.then(() => Promise.all([document.fonts.load('600 30px Manrope'), document.fonts.load('400 17px Inter')])); paint(); build(true); root.dataset.ready = '1'; globalThis.mock = { show, get app() { return app; } };
