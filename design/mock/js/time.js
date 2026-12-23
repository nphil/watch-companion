// The one moment every "today" view looks at. A finger, a throw or the Now button moves it; views only listen.
import { Spring, rubber, clamp, buzz } from './ui.js';
import { NOW, STEP, idx } from './data.js';

export class Time {
  constructor(start = NOW, { min = 40, max = NOW } = {}) { this.t = start; this.min = min; this.max = max; this.subs = []; this.sp = new Spring((x) => { this.t = x; this.emit(); }, start, 420); this.sp.eps = 0.4; this.raf = 0; }
  on(fn) { this.subs.push(fn); fn(this.t, idx(this.t)); return () => { this.subs = this.subs.filter((f) => f !== fn); }; }
  emit() { const i = idx(clamp(this.t, this.min, this.max)); for (const f of this.subs) f(this.t, i); }
  get live() { return this.t > this.max - STEP; }
  hold() { cancelAnimationFrame(this.raf); this.raf = 0; this.sp.stop(); this.base = this.t; } // a new touch takes it over, wherever it is
  by(d, span = 260) { let x = this.base + d; if (x > this.max) x = this.max + rubber(x - this.max, span); if (x < this.min) x = this.min + rubber(x - this.min, span); this.t = x; this.emit(); }
  release(v) { // v in minutes per ms: slows down by itself and comes to rest exactly on a sample
    const TAU = 325; let to = this.t + v * TAU; const out = to >= this.max - 25 || to <= this.min; to = out ? clamp(to, this.min, this.max) : Math.round(to / STEP) * STEP; if (to > this.max - 25) to = this.max;
    if (out || Math.abs(v) < 0.05) { this.glide(to, v); return; }
    let last = performance.now(); const run = (n) => { const dt = Math.min(40, n - last); last = n; this.t = to + (this.t - to) * Math.exp(-dt / TAU); if (Math.abs(this.t - to) < 0.4) { this.t = to; this.emit(); this.raf = 0; return; } this.emit(); this.raf = requestAnimationFrame(run); }; this.raf = requestAnimationFrame(run);
  }
  glide(to, v = 0) { cancelAnimationFrame(this.raf); this.raf = 0; const x = clamp(to, this.min, this.max); this.sp.x = this.t; this.sp.go(x, { v, r: Math.abs(x - this.t) > 700 ? 560 : 380, done: () => { if (x === this.max && !this.quiet) buzz(); } }); }
  now() { this.glide(this.max); }
  set(t) { this.hold(); this.t = clamp(t, this.min, this.max); this.emit(); }
}
