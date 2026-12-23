// The first run, and adding another watch: one thing on the screen at a time.
import { h, ic, buzz, still, mark } from './ui.js';
import { watchScreen } from './art.js';
import { now, setState } from './state.js';

const SPOKES = 72;
const arriving = `<svg viewBox="-150 -150 300 300" width="280" height="280" aria-hidden="true">${Array.from({ length: SPOKES }, (_, i) => { const a = i / SPOKES * Math.PI * 2; const l = 14 + 22 * Math.abs(Math.sin(i / 5)) * (0.6 + 0.4 * Math.sin(i * 1.7)); return `<path style="animation-delay:${i * 55}ms" d="M${(Math.sin(a) * 96).toFixed(1)} ${(-Math.cos(a) * 96).toFixed(1)}L${(Math.sin(a) * (96 + l)).toFixed(1)} ${(-Math.cos(a) * (96 + l)).toFixed(1)}"/>`; }).join('')}</svg>`;
const STEPS = [
  () => h(`<div class="ps"><div class="art"><span class="mkb">${mark}</span></div><h1>Connect your watch</h1><div class="pf"><button class="btn go wide tap" data-n>Connect</button></div></div>`),
  () => h(`<div class="ps"><div class="art find"><i></i><i></i><i></i><span class="mkb">${mark}</span></div><h1>Searching</h1><p class="dim help">Hold the middle left button, choose Pair Phone.</p><div class="pf"></div></div>`),
  () => { const e = h('<div class="ps"><div class="art"></div><h1>Same number on your watch?</h1><p class="dgs" aria-label="482061">482 061</p><div class="pf"><button class="btn go wide tap" data-n>Yes</button><button class="btn wide tap" data-no>No</button></div></div>'); e.querySelector('.art').append(watchScreen('code', 176)); return e; },
  () => h(`<div class="ps"><div class="art come">${arriving}<span>${ic('check')}</span></div><h1>Connected</h1><div class="pf"><button class="btn go wide tap" data-e>Done</button></div></div>`),
];
export function pairing(app, at) { // `at`: a step from the address, shown still
  const first = now.id === 'new'; const p = h(`<section class="page cover pair" aria-label="Connect your watch"><div class="pr"></div><header class="bar"><button class="round glass tap" data-out aria-label="Close">${ic('x')}</button><span></span><span></span></header></section>`); const box = p.querySelector('.pr'); const c = app.cover(p); let t = 0; if (first || at !== undefined) c.now(); p.querySelector('[data-out]')?.addEventListener('click', () => { clearTimeout(t); if (first) show(0); else c.end(); });
  const show = (n) => {
    clearTimeout(t); p.querySelector('.bar').hidden = first && n === 0 || n === 3; const el = STEPS[n](); box.replaceChildren(el); if (!still()) el.animate([{ opacity: 0, transform: 'translate3d(24px,0,0)' }, { opacity: 1, transform: 'none' }], { duration: 280, easing: 'cubic-bezier(.33,1,.68,1)' });
    if (n === 1) t = setTimeout(at === undefined ? () => show(2) : () => { el.querySelector('.help').textContent = 'Keep it near. Close other watch apps.'; }, at === undefined ? 2600 : 20000);
    el.querySelector('[data-n]')?.addEventListener('click', () => { buzz(); at = undefined; show(n + 1); });
    el.querySelector('[data-no]')?.addEventListener('click', () => { at = undefined; show(1); });
    el.querySelector('[data-e]')?.addEventListener('click', () => { if (first) setState('fresh'); app.tab(first ? 'today' : app.cur, true); c.end(); });
  }; show(at ?? (first ? 0 : 1)); return p;
}
