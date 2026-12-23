// The mock-up's frame: dark or light, and the address options used for the pictures.
//   ?t=dark|light  ?state=new|fresh|nosleep|away|syncing|nohome|simple|two  ?p=page (names in app.js)  ?text=2  ?at=minutes back
//   ?y=scrolled by  ?hold=1 keeps a running thing still  ?shot=1 hides these controls
// On a phone the app fills the screen. In a wider window it is a whole iPhone (this page again, with ?shot=1, in a
// frame) scaled to the window's height, so the proportions are always the phone's own.
import { BRAND } from '../brand.js';
import { ic, h } from './ui.js';
import { STATES, now, setState } from './state.js';
import { make } from './app.js';

const q = new URLSearchParams(location.search); const root = document.documentElement; const screen = document.getElementById('screen');
const store = { get: (k) => { try { return localStorage.getItem('mock.' + k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem('mock.' + k, v); } catch { /* private window */ } } };
let theme = q.get('t') ?? store.get('t') ?? 'dark'; let app;
const across = matchMedia('(min-width:500px)'); let view;
const framed = () => { const a = new URLSearchParams(q); a.set('shot', 1); a.set('t', theme); return `?${a}`; };
setState(q.get('state') ?? ''); document.title = BRAND.name; if (q.has('shot')) root.dataset.shot = '1'; root.style.setProperty('--ts', q.get('text') ?? 1); if (+q.get('text') > 1.4) root.dataset.big = '1'; // very large text: rows stack

const bars = '<svg viewBox="0 0 19 12"><rect x="0" y="8" width="3.2" height="4" rx="1"/><rect x="5" y="5.5" width="3.2" height="6.5" rx="1"/><rect x="10" y="3" width="3.2" height="9" rx="1"/><rect x="15" y="0" width="3.2" height="12" rx="1"/></svg>';
const wifi = '<svg viewBox="0 0 17 12"><path d="M8.5 2.5c2.3 0 4.4.9 6 2.4l1.1-1.2A10.4 10.4 0 0 0 8.5.8C5.8.8 3.3 1.9 1.4 3.7l1.1 1.2a8.7 8.7 0 0 1 6-2.400Zm0 3.700c1.300 0 2.500.5 3.500 1.400l1.100-1.200a6.700 6.700 0 0 0-9.200 0L5 7.600c1-.9 2.200-1.400 3.500-1.400Zm0 3.600L10.800 8.700a3.300 3.300 0 0 0-4.600 0l2.300 2.500Z"/></svg>';
const batt = '<svg viewBox="0 0 27 12"><rect x=".5" y=".5" width="23" height="11" rx="3.500" fill="none" stroke="currentColor" opacity=".45"/><rect x="2" y="2" width="17" height="8" rx="2.200"/><path d="M25 4v4c.8-.3 1.400-1.100 1.400-2S25.800 4.300 25 4Z" opacity=".5"/></svg>';

function build() {
  if (across.matches) { view = document.createElement('iframe'); view.id = 'view'; view.title = 'The app'; view.src = framed(); screen.replaceWith(view); return; }
  app = make(screen, q); app.brand = BRAND; screen.append(h('<div class="island"></div>'), h(`<div class="status"><b>${now.clock}</b><span>${bars}${wifi}${batt}</span></div>`)); app.start();
}
function show(t) { theme = t; store.set('t', t); paint(); if (view) { const inner = view.contentWindow.mock; if (inner) inner.show(t); else view.src = framed(); } }
function paint() {
  root.dataset.theme = theme; const dark = theme === 'dark';
  document.getElementById('pick').innerHTML = `<h2>${BRAND.name}</h2><p>Drag, swipe back and pull down like on the phone.</p><div class="pk row"><button data-t="dark" aria-pressed="${dark}">${ic('moon', 'm')}Dark</button><button data-t="light" aria-pressed="${!dark}">${ic('sun', 'm')}Light</button></div><div class="pk">${Object.entries(STATES).map(([k, n]) => `<button data-state="${k}" aria-pressed="${k === now.id}">${n}</button>`).join('')}</div>`;
  document.getElementById('strip').innerHTML = `<div><button data-t="${dark ? 'light' : 'dark'}" aria-label="Switch to ${dark ? 'light' : 'dark'}">${ic(dark ? 'sun' : 'moon')}</button></div>`;
}
addEventListener('click', (e) => { const b = e.target.closest('#pick button,#strip button'); if (!b) return; if (b.dataset.t) { show(b.dataset.t); return; } const a = new URLSearchParams(b.dataset.state ? { state: b.dataset.state } : {}); location.search = a; });
across.addEventListener('change', () => location.reload());
const fit = () => root.style.setProperty('--k', Math.min(1, (innerHeight - 48) / 874)); fit(); addEventListener('resize', fit);
addEventListener('contextmenu', (e) => e.target.closest('#screen') && e.preventDefault());
await document.fonts.ready.then(() => Promise.all([document.fonts.load('600 30px Manrope'), document.fonts.load('400 17px Inter')])); paint(); build(); root.dataset.ready = '1'; globalThis.mock = { show, get app() { return app; } };
