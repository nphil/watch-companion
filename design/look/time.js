// The one moment the clock looks at, and how it moves: a finger, a throw, a tap or Now. Springs are critically damped.
export const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
export const still = () => matchMedia('(prefers-reduced-motion:reduce)').matches;
const rubber = (x, d) => (1 - 1 / (Math.abs(x) * 0.55 / d + 1)) * d * Math.sign(x);

export class Spring { // exact step, the same at 60 and 120 Hz; `z` below 1 swings past its end once
  constructor(paint, x = 0, r = 380, eps = 0.001, z = 1) { Object.assign(this, { paint, x, v: 0, to: x, r, eps, z, raf: 0 }); }
  set(x) { cancelAnimationFrame(this.raf); this.raf = 0; this.x = this.to = x; this.v = 0; this.paint(x); }
  go(to, { v, r, z, done } = {}) { if (v !== undefined) this.v = v; if (r) this.r = r; if (z) this.z = z; this.to = to; this.done = done; if (still()) { this.set(to); done?.(); return; } if (!this.raf) { this.last = performance.now(); this.raf = requestAnimationFrame(this.tick); } }
  tick = (now) => {
    const dt = clamp(now - this.last, 1, 40); this.last = now; const w = 2 * Math.PI / this.r; const d = this.x - this.to; const e = Math.exp(-this.z * w * dt);
    if (this.z >= 1) { const c = this.v + w * d; this.x = this.to + (d + c * dt) * e; this.v = (this.v - w * c * dt) * e; } else { const q = w * Math.sqrt(1 - this.z ** 2); const c = (this.v + this.z * w * d) / q; const [s, k] = [Math.sin(q * dt), Math.cos(q * dt)]; const x = (d * k + c * s) * e; this.v = (-d * q * s + c * q * k) * e - this.z * w * x; this.x = this.to + x; }
    if (Math.abs(this.x - this.to) < this.eps && Math.abs(this.v) < this.eps / 8) { this.x = this.to; this.v = 0; this.raf = 0; this.paint(this.x); this.done?.(); return; }
    this.paint(this.x); this.raf = requestAnimationFrame(this.tick);
  };
  stop() { cancelAnimationFrame(this.raf); this.raf = 0; }
}

export class Time {
  constructor(now, min, moved, rested) { Object.assign(this, { t: now, max: now, min, moved, rested, raf: 0 }); this.sp = new Spring((x) => { this.t = x; moved(x); }, now, 420, 0.4); }
  get live() { return this.t > this.max - 2.5; }
  hold() { cancelAnimationFrame(this.raf); this.raf = 0; this.sp.stop(); this.base = this.t; }
  by(d) { let x = this.base + d; if (x > this.max) x = this.max + rubber(x - this.max, 45); if (x < this.min) x = this.min + rubber(x - this.min, 45); this.t = x; this.moved(x); }
  release(v) { // minutes per millisecond: runs out by itself and rests on five minutes, or on now
    const TAU = 325; let to = this.t + v * TAU; const out = to >= this.max - 12 || to <= this.min; to = out ? clamp(to, this.min, this.max) : Math.round(to / 5) * 5; if (to > this.max - 12) to = this.max; if (out || Math.abs(v) < 0.03) { this.glide(to, v); return; }
    let last = performance.now(); const run = (n) => { const dt = Math.min(40, n - last); last = n; this.t = to + (this.t - to) * Math.exp(-dt / TAU); if (Math.abs(this.t - to) < 0.4) { this.t = to; this.moved(to); this.raf = 0; this.rested(); return; } this.moved(this.t); this.raf = requestAnimationFrame(run); }; this.raf = requestAnimationFrame(run);
  }
  glide(to, v = 0) { cancelAnimationFrame(this.raf); this.raf = 0; const x = clamp(to, this.min, this.max); this.sp.x = this.t; this.sp.go(x, { v, r: Math.abs(x - this.t) > 400 ? 560 : 380, done: () => this.rested() }); }
}
