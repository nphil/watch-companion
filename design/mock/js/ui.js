// How things move and how screens stack: springs, pushes, swipe back, sheets, pull to sync, the tab bar.
// Rules (Lucent section 8): the finger leads one to one, letting go settles on a critically damped spring from the
// finger's own speed, a new touch takes over mid-way, and only transform and opacity ever change.
import { ic } from './icons.js';

export { ic } from './icons.js';
export const R = { snap: 260, page: 380, sheet: 420 }; // spring response in ms: small things, pushes, sheets
export const still = () => matchMedia('(prefers-reduced-motion:reduce)').matches;
export const h = (html) => { const t = document.createElement('template'); t.innerHTML = html.trim(); return t.content.firstElementChild; };
export const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
export const rubber = (x, d) => (1 - 1 / (Math.abs(x) * 0.55 / d + 1)) * d * Math.sign(x);
export const buzz = () => navigator.vibrate?.(6);

export class Spring { // exact step, so it is the same at 60 and 120 Hz
  constructor(paint, x = 0, response = R.snap) { this.paint = paint; this.x = x; this.v = 0; this.to = x; this.r = response; this.raf = 0; }
  set(x) { cancelAnimationFrame(this.raf); this.raf = 0; this.x = this.to = x; this.v = 0; this.paint(x); }
  go(to, { v, r, done } = {}) {
    if (v !== undefined) this.v = v; if (r) this.r = r; this.to = to; this.done = done; if (still()) { this.set(to); done?.(); return this; }
    if (!this.raf) { this.last = performance.now(); this.raf = requestAnimationFrame(this.tick); } return this;
  }
  tick = (now) => {
    const dt = clamp(now - this.last, 1, 40); this.last = now; const w = 2 * Math.PI / this.r; const d = this.x - this.to; const e = Math.exp(-w * dt); const c = this.v + w * d;
    this.x = this.to + (d + c * dt) * e; this.v = (this.v - w * c * dt) * e; const eps = this.eps ?? 0.2;
    if (Math.abs(this.x - this.to) < eps && Math.abs(this.v) < eps / 20) { this.x = this.to; this.v = 0; this.raf = 0; this.paint(this.x); this.done?.(); return; }
    this.paint(this.x); this.raf = requestAnimationFrame(this.tick);
  };
  stop() { cancelAnimationFrame(this.raf); this.raf = 0; }
}

// One finger or the mouse. `axis` decides which direction claims it; the other direction is left to the page.
export function drag(el, { axis = 'x', start, move, end, tap, when = () => true, slop = 6 }) {
  let s = null; let live = false; let hist = [];
  const speed = () => { const now = performance.now(); const h = hist.filter((p) => now - p.t < 70); if (h.length < 2) return [0, 0]; const a = h[0]; const b = h.at(-1); const dt = Math.max(8, b.t - a.t); return [(b.x - a.x) / dt, (b.y - a.y) / dt]; };
  const down = (e) => { if (e.button || (s && s.id !== e.pointerId) || !when(e)) return; s = { x: e.clientX, y: e.clientY, id: e.pointerId, t: performance.now() }; live = false; hist = [{ x: s.x, y: s.y, t: s.t }]; };
  const mv = (e) => {
    if (!s || e.pointerId !== s.id) return; const dx = e.clientX - s.x; const dy = e.clientY - s.y; hist.push({ x: e.clientX, y: e.clientY, t: performance.now() }); if (hist.length > 24) hist.shift();
    if (!live) { const [m, o] = axis === 'x' ? [dx, dy] : axis === 'y' ? [dy, dx] : [Math.hypot(dx, dy), 0]; if (Math.abs(o) > slop && Math.abs(o) >= Math.abs(m)) { s = null; return; } if (Math.abs(m) < slop) return; if (start && start({ dx, dy, e, x0: s.x, y0: s.y }) === false) { s = null; return; } live = true; s.ox = dx; s.oy = dy; el.setPointerCapture?.(e.pointerId); }
    e.stopPropagation(); move?.({ dx: dx - s.ox, dy: dy - s.oy, x: e.clientX, y: e.clientY, e });
  };
  const up = (e) => { if (!s || e.pointerId !== s.id) return; const was = s; s = null; if (live) { live = false; const [vx, vy] = e.type === 'pointercancel' ? [0, 0] : speed(); el.dataset.dragged = '1'; setTimeout(() => delete el.dataset.dragged, 0); end?.({ vx, vy, x: e.clientX, y: e.clientY, dx: e.clientX - was.x, dy: e.clientY - was.y }); } else if (e.type === 'pointerup' && Math.hypot(e.clientX - was.x, e.clientY - was.y) < 8) tap?.({ x: e.clientX, y: e.clientY, e }); };
  el.addEventListener('pointerdown', down); el.addEventListener('pointermove', mv); el.addEventListener('pointerup', up); el.addEventListener('pointercancel', up);
  el.addEventListener('click', (e) => { if (el.dataset.dragged) { e.stopPropagation(); e.preventDefault(); } }, true);
}

// A page scrolls natively. With a mouse it can also be thrown, so the desktop preview feels like the phone.
export function scroller(page, { onScroll } = {}) {
  const s = page.querySelector('.scroll'); const bar = page.querySelector('.bar'); if (!s) return;
  const edge = page.querySelector('.edge'); const mid = bar?.querySelector('.mid'); const from = +(page.dataset.title ?? 44); let shown = -1;
  const paint = () => { const y = s.scrollTop; const a = clamp((y - 4) / 28, 0, 1); const b = clamp((y - from) / 16, 0, 1); if (a + b * 2 !== shown) { shown = a + b * 2; if (edge) edge.style.opacity = a; if (mid && !mid.dataset.fixed) mid.style.opacity = b; } onScroll?.(y); };
  s.addEventListener('scroll', paint, { passive: true }); paint();
  let y0 = 0; let raf = 0;
  s.addEventListener('pointerdown', () => cancelAnimationFrame(raf));
  drag(s, { axis: 'y', when: (e) => e.pointerType === 'mouse' && !e.target.closest('[data-y]') && !page.pull?.busy, start: () => { y0 = s.scrollTop; }, move: ({ dy }) => { const want = y0 - dy; if (want < 0 && page.pull) page.pull.by(-want); s.scrollTop = want; }, end: ({ vy }) => { page.pull?.drop(); let v = -vy; let last = performance.now(); const run = (n) => { const dt = Math.min(40, n - last); last = n; s.scrollTop += v * dt; v *= Math.exp(-dt / 325); if (Math.abs(v) > 0.02) raf = requestAnimationFrame(run); }; if (Math.abs(v) > 0.1) raf = requestAnimationFrame(run); } });
}

// Pull to sync: the glyph fills as the finger pulls, turns while the watch answers, and says once what came in.
export function pullToSync(page, app) {
  const s = page.querySelector('.scroll'); const g = h(`<div class="pull" aria-hidden="true"><div class="pull-g">${syncMark}</div></div>`); page.append(g); const lift = page.querySelector('.lift') ?? s.firstElementChild;
  const paint = (y) => { const k = clamp(y / 72, 0, 1); lift.style.transform = y ? `translate3d(0,${y}px,0)` : ''; g.style.opacity = k; g.style.transform = `translate3d(0,${y * 0.5}px,0) scale(${0.6 + k * 0.4}) rotate(${k * 200}deg)`; };
  const sp = new Spring(paint, 0, R.page); let raw = 0;
  const me = page.pull = { busy: false, by(px) { if (me.busy) return; raw = px; sp.stop(); const y = rubber(px, 190); if (y > 72 && !me.armed) { me.armed = true; buzz(); g.classList.add('armed'); } if (y < 60) { me.armed = false; g.classList.remove('armed'); } sp.x = y; sp.v = 0; paint(y); },
    drop() { if (!raw || me.busy) return; raw = 0; if (!me.armed) { sp.go(0); return; } me.armed = false; me.busy = true; g.classList.add('spin'); sp.go(64); app.sync().then(() => { g.classList.remove('spin', 'armed'); me.busy = false; sp.go(0); }); } };
  let t = null; s.addEventListener('touchstart', (e) => { t = s.scrollTop <= 0 && e.touches.length === 1 ? { x: e.touches[0].clientX, y: e.touches[0].clientY } : null; }, { passive: true });
  s.addEventListener('touchmove', (e) => { if (!t) return; const dx = e.touches[0].clientX - t.x; const dy = e.touches[0].clientY - t.y; if (!t.on) { if (dy < 0 || Math.abs(dx) > Math.abs(dy)) { t = null; return; } if (dy < 7) return; t.on = true; } if (e.cancelable) e.preventDefault(); me.by(Math.max(0, dy - 7)); }, { passive: false });
  const off = () => { if (t?.on) me.drop(); t = null; }; s.addEventListener('touchend', off); s.addEventListener('touchcancel', off);
}
// The app's own mark at glyph size: a disc with a bite, and the small lit disc in it. No name in it anywhere.
export const mark = '<svg class="mk" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M13.1 3.06A9 9 0 1 0 20.94 10.9 5.6 5.6 0 0 1 13.1 3.06Z"/><circle class="lit" cx="17.6" cy="6.4" r="3.1"/></svg>';
export const syncMark = '<svg class="mk" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="5.4" fill="currentColor"/><circle class="lit" cx="19.2" cy="7" r="2.6"/></svg>';

const sectionBar = (title, { back, right = '', fixed } = {}) => `<div class="edge"></div><header class="bar">${back ? `<button class="round glass tap" data-back aria-label="Back">${ic('chevron-left')}</button>` : '<span></span>'}<b class="mid" ${fixed ? 'data-fixed="1"' : ''}>${title}</b><span class="right"><i class="sync-g">${syncMark}</i>${right}</span></header>`;
export const page = ({ title, back = true, right, body, cls = '', big = true, fixed }) => h(`<section class="page ${cls}" aria-label="${title}"><div class="scroll"><div class="lift">${big ? `<h1 class="big">${title}</h1>` : ''}${body}</div></div>${sectionBar(title, { back, right, fixed })}</section>`);

export class App {
  constructor(screen, tabs, { onTab } = {}) {
    this.screen = screen; this.tabs = tabs; this.onTab = onTab; this.host = h('<div class="host"></div>'); screen.append(this.host); this.stacks = {}; this.cur = null; this.busySync = null;
    this.bar = h(`<nav class="tabbar glass" aria-label="Main"><i class="lens"></i>${tabs.map((t) => `<button data-t="${t.id}">${ic(t.icon)}<span>${t.label}</span>${t.dot ? '<i class="dot"></i>' : ''}</button>`).join('')}</nav>`); screen.append(h('<i class="tab-edge"></i>'), this.bar);
    this.lens = new Spring((x) => { this.bar.firstElementChild.style.transform = `translate3d(${x}px,0,0) scale(${this.grip ? 1.08 : 1})`; }, 0, 300); const btn = () => [...this.bar.querySelectorAll('button')]; let x0 = 0;
    const near = (x) => { const r = this.bar.getBoundingClientRect(); return clamp(Math.floor((x - r.x - 4) / ((r.width - 8) / tabs.length)), 0, tabs.length - 1); };
    drag(this.bar, { axis: 'x', start: () => { this.grip = true; this.lens.stop(); x0 = this.lens.x; }, move: ({ dx, x }) => { this.lens.x = clamp(x0 + dx, -4, this.unit() * (tabs.length - 1) + 4); this.lens.v = 0; this.lens.paint(this.lens.x); btn().forEach((b, i) => b.classList.toggle('on', i === near(x))); }, end: ({ x }) => { this.grip = false; this.tab(tabs[near(x)].id); }, tap: ({ x }) => { const t = tabs[near(x)].id; buzz(); if (t === this.cur) this.again(); else this.tab(t); } });
    this.bar.addEventListener('click', (e) => { const b = e.target.closest('button'); if (b && e.detail === 0) this.tab(b.dataset.t); }); // keyboard and VoiceOver
    screen.addEventListener('click', (e) => { if (e.target.closest('[data-back]')) this.back(); });
    this.swipe();
  }
  unit() { return (this.bar.clientWidth - 8) / this.tabs.length; }
  get stack() { return this.stacks[this.cur]; }
  tab(id, now) {
    const i = this.tabs.findIndex((t) => t.id === id); if (now) this.lens.set(this.unit() * i); else this.lens.go(this.unit() * i); this.bar.querySelectorAll('button').forEach((b, k) => { b.classList.toggle('on', k === i); b.setAttribute('aria-current', k === i ? 'page' : 'false'); });
    if (id === this.cur) return; const old = this.stack; this.cur = id; const fresh = !this.stacks[id];
    if (fresh) { const box = h('<div class="stack"></div>'); this.host.append(box); this.stacks[id] = { box, pages: [] }; const p = this.tabs[i].make(this); box.append(p); this.stacks[id].pages.push(p); p.mounted?.(); }
    if (old) { old.box.classList.remove('in'); old.box.classList.add('out'); setTimeout(() => old.box.classList.remove('out'), 140); } this.stack.box.classList.add('in'); this.stack.pages.at(-1).shown?.(); this.onTab?.(id);
  }
  again() { const s = this.stack; if (s.pages.length > 1) { this.back(); return; } const p = s.pages[0]; if (p.again) p.again(); else p.querySelector('.scroll')?.scrollTo({ top: 0, behavior: 'smooth' }); }
  place(top, under, k) { const w = this.screen.clientWidth; top.style.transform = k >= 1 ? '' : `translate3d(${(1 - k) * w}px,0,0)`; if (under) { under.style.transform = k <= 0 ? '' : `translate3d(${-k * w * 0.28}px,0,0)`; under.veil.style.opacity = k; } }
  veil(p) { if (!p.veil) { p.veil = h('<i class="veil"></i>'); p.append(p.veil); } }
  push(p, now) {
    const s = this.stack; const under = s.pages.at(-1); this.veil(under); p.classList.add('over'); s.box.append(p); s.pages.push(p); p.mounted?.(); under.inert = true;
    const sp = p.sp = new Spring((k) => this.place(p, under, k), 0, R.page); sp.eps = 0.0008; if (now || still()) { sp.set(1); under.classList.add('deep'); return p; } this.place(p, under, 0); sp.go(1, { done: () => under.classList.add('deep') }); return p;
  }
  back(v = 0) { const s = this.stack; if (s.pages.length < 2) return; const p = s.pages.pop(); const under = s.pages.at(-1); under.inert = false; under.classList.remove('deep'); under.shown?.(); p.sp.go(0, { v, done: () => { p.gone?.(); p.remove(); under.style.transform = ''; } }); }
  swipe() { // back from anywhere that does not itself move sideways, as on the current iPhone
    let p = null; let w = 1;
    drag(this.host, { axis: 'x', slop: 9, when: (e) => this.stack.pages.length > 1 && !e.target.closest('[data-x]'), start: ({ dx }) => { if (dx < 0) return false; p = this.stack.pages.at(-1); w = this.screen.clientWidth; this.stack.pages.at(-2).classList.remove('deep'); p.sp.stop(); return true; },
      move: ({ dx }) => { p.sp.x = 1 - clamp(dx / w, 0, 1); p.sp.v = 0; p.sp.paint(p.sp.x); }, end: ({ vx, dx }) => { if (dx / w > 0.42 && vx > -0.2 || vx > 0.45) this.back(-vx / w); else { const under = this.stack.pages.at(-2); p.sp.go(1, { v: -vx / w, done: () => under.classList.add('deep') }); } } });
  }
  sheet(body, { title = '', full = false, done, close = 'x' } = {}) {
    const w = h(`<div class="sheet-wrap"><i class="scrim"></i><section class="sheet glass ${full ? 'full' : ''}" role="dialog" aria-modal="true" aria-label="${title}"><i class="grab"></i><header class="sheet-h"><button class="round tap" data-x-close aria-label="Close">${ic(close)}</button><b>${title}</b>${done ? `<button class="round go tap" data-done aria-label="Done">${ic('check')}</button>` : '<span></span>'}</header><div class="sheet-b"></div></section></div>`);
    const s = w.querySelector('.sheet'); const scrim = w.firstElementChild; w.querySelector('.sheet-b').append(body); this.screen.append(w); const H = s.offsetHeight + 24; { const q = w.querySelector('.sheet-b'); if (q.scrollHeight <= q.clientHeight + 1) q.style.touchAction = 'none'; } this.host.inert = true;
    const sp = new Spring((y) => { s.style.transform = y ? `translate3d(0,${y}px,0)` : ''; scrim.style.opacity = 1 - clamp(y / H, 0, 1); }, H, R.sheet); sp.set(H); sp.go(0); let shut = false;
    const end = (v = 0) => { if (shut) return; shut = true; this.host.inert = false; sp.go(H, { v, done: () => { w.remove(); } }); }; const sb = w.querySelector('.sheet-b');
    drag(s, { axis: 'y', when: (e) => !e.target.closest('[data-y]') && (sb.scrollTop <= 0 || !e.target.closest('.sheet-b')), start: ({ dy }) => dy > 0 || sb.scrollHeight <= sb.clientHeight + 1, move: ({ dy }) => { const y = dy < 0 ? rubber(dy, 60) : dy; sp.stop(); sp.x = y; sp.v = 0; sp.paint(y); }, end: ({ vy, dy }) => { if (dy > H * 0.35 || vy > 0.5) end(vy); else sp.go(0, { v: vy }); } });
    scrim.addEventListener('click', () => end()); w.querySelector('[data-x-close]').addEventListener('click', () => end()); w.querySelector('[data-done]')?.addEventListener('click', () => { done(); end(); }); return { end, el: w };
  }
  cover(p) { this.screen.append(p); const H = this.screen.clientHeight; const sp = new Spring((y) => { p.style.transform = y ? `translate3d(0,${y}px,0)` : ''; }, H, R.sheet); sp.set(H); sp.go(0); return { end: () => sp.go(H, { done: () => p.remove() }), now: () => sp.set(0) }; }
  sync() { if (!this.busySync) { this.screen.classList.add('syncing'); this.busySync = new Promise((r) => setTimeout(r, 1500)).then(() => { this.screen.classList.remove('syncing'); this.busySync = null; this.toast('Up to date'); }); } return this.busySync; }
  quick() { clearTimeout(this.qt); this.screen.classList.add('syncing'); this.qt = setTimeout(() => this.screen.classList.remove('syncing'), 900); } // a setting going to the watch: only the small glyph
  toast(text, icon = 'check') { this.screen.querySelector('.toast')?.remove(); const t = h(`<div class="toast glass" role="status">${ic(icon)}<span>${text}</span></div>`); this.screen.append(t); const sp = new Spring((y) => { t.style.transform = `translate3d(-50%,${y}px,0)`; t.style.opacity = clamp(1 + y / 40, 0, 1); }, -40, R.page); sp.set(-40); sp.go(0); setTimeout(() => sp.go(-40, { done: () => t.remove() }), 1700); }
}

// small controls
export const sw = (on, name) => `<button class="sw" role="switch" aria-checked="${!!on}" aria-label="${name}"><i>${ic('check')}</i></button>`;
export function switches(root, fn) { root.addEventListener('click', (e) => { const b = e.target.closest('.sw'); if (!b) return; const on = b.getAttribute('aria-checked') !== 'true'; b.setAttribute('aria-checked', on); buzz(); fn?.(b, on); }); }
export const seg = (items, on = 0) => `<div class="seg" role="tablist" data-x><i></i>${items.map((t, i) => `<button role="tab" aria-selected="${i === on}">${t}</button>`).join('')}</div>`;
export function bindSeg(el, fn, at = 0) { const b = [...el.querySelectorAll('button')]; const sp = new Spring((x) => { el.firstElementChild.style.transform = `translate3d(${x}px,0,0)`; }); const u = () => (el.clientWidth - 6) / b.length; let i = at; const go = (k, now) => { i = k; b.forEach((x, n) => x.setAttribute('aria-selected', n === k)); if (now) sp.set(u() * k); else sp.go(u() * k); }; el.style.setProperty('--n', b.length); b.forEach((x, k) => x.addEventListener('click', () => { if (k === i) return; go(k); buzz(); fn(k); })); new ResizeObserver(() => go(i, true)).observe(el); return { go }; }
export function swap(box, make, dir) { const a = box.firstElementChild; const n = make(); box.replaceChildren(n); if (a && !still()) n.animate([{ opacity: 0, transform: `translate3d(${dir * 18}px,0,0)` }, { opacity: 1, transform: 'none' }], { duration: 220, easing: 'cubic-bezier(.33,1,.68,1)' }); }
// Text that changes while the finger moves: written only when it differs.
export const put = (el, t) => { if (el.__t !== t) { el.__t = t; el.textContent = t; } };

// A drawing that will only be moved from now on becomes a picture: moving a picture costs nothing, moving a canvas is copied each frame.
export function freeze(c) { const turn = c.turn = (c.turn ?? 0) + 1; c.toBlob((b) => { if (!b || c.turn !== turn) return; const i = new Image(); i.alt = ''; i.draggable = false; i.src = URL.createObjectURL(b); i.decode().then(() => { URL.revokeObjectURL(i.src); if (c.turn !== turn || !c.isConnected) return; i.style.cssText = c.style.cssText; c.pic?.remove(); c.pic = i; c.after(i); c.style.display = 'none'; c.width = c.height = 0; }, () => {}); }); }
export function thaw(c) { c.turn = (c.turn ?? 0) + 1; c.style.display = ''; c.pic?.remove(); c.pic = null; }
