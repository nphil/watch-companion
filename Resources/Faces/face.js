/*
 * Watch face: draws a design (FORMAT.md) into 176 x 176 one-bit pixels and writes its bytes (tools/face.mjs).
 * No DOM, no require, no I/O: runs in a browser, Bun and JavaScriptCore. Sets globalThis.FaceEngine.
 * The drawing primitives copy the simulator's pixels for the watch's own calls (drawLine, drawArc, fillCircle,
 * fillPolygon, fillRectangle, bitmap fonts).
 */
(function () {
  'use strict';
  const W = 176, INK = 1, PAPER = 0;
  // pixels the glass shows, per row ("from-to,from-to")
  const MASK = ';40-113,138-149;39-112,134-153;38-111,132-155;36-110,130-157;34-109,128-159;33-108,126-161;31-108,125-162;30-107,124-163;29-106,123-164;27-106,122-165;26-105,121-166;25-105,120-167;24-104,119-168;22-104,118-169;21-103,118-169;20-103,117-170;19-103,117-170;18-102,116-171;17-102,116-171;16-102,115-172;15-101,115-172;14-101,114-173;14-101,114-173;13-101,114-173;12-100,114-173;11-100,113-174;10-100,113-174;10-100,113-174;9-100,113-174;8-100,113-174;7-100,113-174;7-100,113-174;6-100,113-174;5-100,113-174;5-100,113-174;4-100,113-174;3-100,113-174;3-100,114-173;2-101,114-173;1-101,114-173;1-101,114-173;1-101,115-172;1-102,115-172;1-102,116-171;1-102,116-171;1-103,117-170;1-103,117-170;1-103,118-169;1-104,118-169;1-104,119-168;1-105,120-167;1-105,121-166;1-106,122-165;1-106,123-164;1-107,124-163;1-108,125-162;1-108,126-161;1-109,128-159;1-110,130-157;1-111,132-155;1-112,134-153;1-113,138-149,174-174;1-114,173-174;1-115,172-174;1-116,171-174;1-117,170-174;1-119,168-174;1-120,167-174;1-122,165-174;1-124,163-174;1-126,161-174;1-128,159-174;1-132,155-174;1-136,151-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;1-174;2-173;3-172;3-172;4-171;5-170;5-170;6-169;7-168;7-168;8-167;9-166;10-165;10-165;11-164;12-163;13-162;14-161;14-161;15-160;16-159;17-158;18-157;19-156;20-155;21-154;22-153;24-151;25-150;26-149;27-148;29-146;30-145;31-144;33-142;34-141;36-139;38-137;39-136;40-135;';
  const VISIBLE = new Uint8Array(W * W);
  MASK.split(';').forEach((row, y) => row && row.split(',').forEach((r) => {
    const [a, b] = r.split('-').map(Number);
    VISIBLE.fill(1, y * W + a, y * W + b + 1);
  }));

  // ------------------------------------------------------------------ the format's words (index = byte code)
  const DRAW = [null, 'line', 'arc', 'disc', 'box', 'shape', 'picture', 'text', 'time', 'hands', 'icon', 'window', 'gauge', 'ring', 'span', 'graph', 'sun', 'marks', 'path', 'moon', 'orb', 'week', 'daybar', 'map'];
  const VALUES = { none: 0, pulse: 1, energy: 2, stress: 3, steps: 4, floors: 5, calories: 6, distance: 7, recovery: 8, battery: 9, days: 10, solar: 11,
    altitude: 12, climb: 13, pressure: 14, date: 15, weekday: 16, day: 17, month: 18, week: 19, seconds: 20, ampm: 21, sunrise: 22, sunset: 23,
    sun: 24, light: 25, weather: 26, temperature: 27, rain: 28, wind: 29, event: 30, messages: 31, alarms: 32,
    home1: 40, home2: 41, home3: 42, home4: 43, home5: 44, home6: 45, home7: 46, home8: 47, words: 48, sleep: 49, daylight: 50, moon: 33, zone: 34 };
  const FONTS = ['s', 'm', 'l', 'b30', 'round27', 'round34', 'round38', 'round66', 'thin34', 'icons', 'cell46', 'seg40', 'seg18', 'deco52', 'roman'];
  const TEXT_FONTS = ['s', 'm', 'l', 'b30', 'seg18', 'roman'], TIME_FONTS = ['round27', 'round34', 'round38', 'round66', 'thin34', 'cell46', 'seg40', 'seg18', 'deco52'];
  const WHEN = ['always', 'rest', 'raised', 'day', 'night', 'away', 'dawn', 'dusk', 'noon', 'dark', 'falling'];
  const ALIGN = ['center', 'left', 'right'], FORMS = ['line', 'big', 'small', 'head', 'sub'], PARTS = ['all', 'hours', 'minutes'];
  const STYLES = ['line', 'bars', 'area'], HANDS = ['line', 'baton', 'taper', 'open', 'outline'], MARKS = ['line', 'dot'];
  const ICONS = ['heart', 'bolt', 'steps', 'stairs', 'flame', 'sun', 'moon', 'calendar', 'mail', 'bell', 'mountain', 'thermometer', 'wave', 'drop', 'wind', 'house', 'storm'];
  const SYMBOL = { pulse: 'heart', energy: 'bolt', steps: 'steps', floors: 'stairs', calories: 'flame', event: 'calendar', messages: 'mail', alarms: 'bell',
    altitude: 'mountain', climb: 'mountain', temperature: 'thermometer', stress: 'wave', rain: 'drop', wind: 'wind', sunrise: 'sun', sunset: 'sun', sun: 'sun', light: 'sun', moon: 'moon', weather: 'sun' };
  for (let i = 1; i <= 8; i++) SYMBOL['home' + i] = 'house';
  const RANGE = { pulse: [45, 135], energy: [0, 100], stress: [0, 100], battery: [0, 100], steps: [0, 8000], pressure: [980, 1040] };
  const GRAPH_RANGE = { pulse: [40, 170], energy: [0, 100], stress: [0, 100], pressure: null };
  const LOW = 15, AIR = 3;

  // ------------------------------------------------------------------ primitives
  const rnd = (v) => Math.floor(v + 0.5);
  const mod = (v, m) => ((v % m) + m) % m;
  const clamp = (v) => Math.max(0, Math.min(1, v));
  function polar(cx, cy, r, deg) {
    const a = deg * Math.PI / 180;
    return [rnd(cx + r * Math.sin(a)), rnd(cy - r * Math.cos(a))];
  }

  function Canvas() {
    const bits = new Uint8Array(W * W);
    const px = (x, y, c) => { if (x >= 0 && y >= 0 && x < W && y < W) bits[y * W + x] = c; };
    function rect(x, y, w, h, c) {
      for (let j = Math.max(0, y); j < Math.min(W, y + h); j++)
        for (let i = Math.max(0, x); i < Math.min(W, x + w); i++) bits[j * W + i] = c;
    }
    /** drawLine: a w x w square along the line; the end point itself is left out. */
    function line(x0, y0, x1, y1, w, c) {
      const dx = x1 - x0, dy = y1 - y0, n = Math.max(Math.abs(dx), Math.abs(dy)), o = w >> 1;
      for (let k = 0; k < n; k++)
        rect(Math.floor((2 * x0 * n + 2 * dx * k + n) / (2 * n)) - o, Math.floor((2 * y0 * n + 2 * dy * k + n) / (2 * n)) - o, w, w, c);
    }
    function circle(cx, cy, r, c) {
      for (let dy = -r; dy <= r; dy++) {
        const h = Math.floor(Math.sqrt((r + 0.4) * (r + 0.4) - dy * dy));
        rect(cx - h, cy + dy, 2 * h + 1, 1, c);
      }
    }
    /** drawArc, clockwise from a0 to a1 (0 = 12 o'clock); a full circle when they are a turn apart. */
    function arc(cx, cy, r, a0, a1, w, c) {
      const sweep = a1 - a0 >= 360 ? 360 : mod(a1 - a0, 360);
      const lo = r - w / 2 - 0.05, hi = r + w / 2 - 0.05, m = Math.ceil(hi);
      for (let dy = -m; dy <= m; dy++) for (let dx = -m; dx <= m; dx++) {
        const d = Math.sqrt(dx * dx + dy * dy);
        if (d < lo || d > hi) continue;
        if (sweep < 360 && mod(Math.atan2(dx, -dy) * 180 / Math.PI - a0 + 1e-6, 360) > sweep + 2e-6) continue;
        px(cx + dx, cy + dy, c);
      }
    }
    function polygon(pts, c) {
      let top = Infinity, bottom = -Infinity;
      for (const p of pts) { top = Math.min(top, p[1]); bottom = Math.max(bottom, p[1]); }
      for (let y = Math.max(0, top); y <= Math.min(W - 1, bottom); y++) {
        const xs = [];
        for (let i = 0; i < pts.length; i++) {
          const [x0, y0] = pts[i], [x1, y1] = pts[(i + 1) % pts.length];
          if (y0 === y1) { if (y === y0) xs.push(x0, x1); continue; }
          if (y >= Math.min(y0, y1) && y <= Math.max(y0, y1)) xs.push(x0 + (x1 - x0) * (y - y0) / (y1 - y0));
        }
        xs.sort((a, b) => a - b);
        // convex shapes and most others: span between pairs of crossings
        const u = xs.filter((v, i) => i === 0 || v !== xs[i - 1]);
        if (u.length < 3) { if (u.length) rect(Math.ceil(u[0] - 0.5), y, Math.floor(u[u.length - 1] + 0.5) - Math.ceil(u[0] - 0.5) + 1, 1, c); continue; }
        for (let i = 0; i + 1 < u.length; i += 2) rect(Math.ceil(u[i] - 0.5), y, Math.floor(u[i + 1] + 0.5) - Math.ceil(u[i] - 0.5) + 1, 1, c);
      }
    }
    return { bits, px, rect, line, circle, arc, polygon };
  }

  // ------------------------------------------------------------------ fonts (fonts/atlas.js)
  const rowCache = new WeakMap();
  function rows(g) {
    let r = rowCache.get(g);
    if (!r) rowCache.set(g, r = g[5] ? g[5].split(',').map((s) => parseInt(s, 16)) : []);
    return r;
  }
  function textWidth(font, s) {
    let w = 0;
    for (const ch of s) { const g = font.glyphs[ch]; if (g) w += g[0]; }
    return w;
  }
  /** drawText: x = left edge, y = top of the line box. */
  function drawText(cv, font, x, y, s, c) {
    for (const ch of s) {
      const g = font.glyphs[ch];
      if (!g) continue;
      const [adv, xo, yo, w] = g, r = rows(g);
      for (let j = 0; j < r.length; j++) {
        let v = r[j];
        for (let i = w - 1; i >= 0 && v; i--) { if (v % 2) cv.px(x + xo + i, y + yo + j, c); v = Math.floor(v / 2); }
      }
      x += adv;
    }
  }
  const centred = (cv, font, x, y, s, c) => drawText(cv, font, x - Math.floor(textWidth(font, s) / 2), y - Math.floor(font.lineHeight / 2), s, c);

  // ------------------------------------------------------------------ values
  const pad = (n) => (n < 10 ? '0' : '') + n;
  const comma = (n) => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  const short = (n) => (n < 1000 ? String(n) : (n / 1000).toFixed(n < 9950 ? 1 : 0) + 'k');
  const has = (v) => v !== null && v !== undefined && v !== '';
  const clock = (min, h12) => { const h = Math.floor(mod(min, 1440) / 60); return (h12 ? h % 12 || 12 : h) + ':' + pad(mod(min, 60)); };
  const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /** every form of one value word: {line, big, small, head, sub, window: [value, word]} */
  function value(word, ctx) {
    const D = ctx.data, M = ctx.moment, out = (line, big, small, head, sub, window) =>
      ({ line, big, small, head: head === undefined ? line : head, sub: sub || '', window: window || [big, small] });
    const num = (v, unit, label, smallWord) => {
      const b = has(v) ? v + unit : '--';
      return out(b + (label ? ' ' + label : ''), b, smallWord || label);
    };
    const n = has(D[word]) ? Math.round(D[word]) : null;
    const deg = (c) => (has(c) ? Math.round(D.units && D.units.temperature === 'F' ? c * 9 / 5 + 32 : c) + '°' : '--');
    const feet = !(D.units && D.units.elevation === 'm');
    const height = (m) => Math.round(feet ? m * 3.28084 : m);
    const sunEvent = (rising) => {
      const at = rising ? D.sunrise : D.sunset, name = rising ? 'sunrise' : 'sunset';
      const t = has(at) ? clock(at, ctx.h12) : '--';
      return out((rising ? 'Sunrise ' : 'Sunset ') + t, t, name, t, name, [t, rising ? 'rise' : 'set']);
    };
    const climb = () => {
      if (!has(D.climb)) return '';
      const c = height(D.climb);
      return c === 0 ? 'level' : (c > 0 ? '▲' : '▼') + comma(Math.abs(c)) + (feet ? ' ft/h' : ' m/h');
    };
    switch (word) {
      case 'pulse': case 'energy': case 'stress': case 'floors': {
        const label = word === 'pulse' ? 'bpm' : word;
        return num(n, '', label);
      }
      case 'steps': { const b = has(n) ? short(n) : '--'; return out((has(n) ? comma(n) : '--') + ' steps', b, 'steps', b + ' steps'); }
      case 'calories': { const b = has(n) ? short(n) : '--'; return out((has(n) ? comma(n) : '--') + ' kcal', b, 'kcal'); }
      case 'distance': {
        const mi = !(D.units && D.units.distance === 'km'), v = has(D.distance) ? (D.distance / (mi ? 1609.344 : 1000)).toFixed(1) : '--';
        return out(v + (mi ? ' mi' : ' km'), v, mi ? 'mi' : 'km');
      }
      case 'recovery': { const b = has(n) ? n + 'h' : '--'; return out(b + ' recovery', b, 'recovery', b, 'recovery', [b, 'rest']); }
      case 'battery': { const b = has(n) ? n + '%' : '--'; return out(b, b, 'battery', b, 'battery'); }
      case 'solar': { const b = has(n) ? n + '%' : '--'; return out(b + ' solar', b, 'solar', b, 'solar'); }
      case 'days': {
        const b = has(n) ? String(n) : '--', unit = n === 1 ? 'day' : 'days';
        return out(b + ' ' + unit, b, unit, undefined, has(D.battery) ? Math.round(D.battery) + '%' : '');
      }
      case 'altitude': {
        const b = has(D.altitude) ? comma(height(D.altitude)) : '--', unit = feet ? 'ft' : 'm';
        return out(b + ' ' + unit, b, unit, undefined, climb(), [has(D.altitude) ? String(height(D.altitude)) : '--', unit]);
      }
      case 'climb': { const c = has(D.climb) ? comma(Math.abs(height(D.climb))) : '--'; return out(climb() || '--', c, feet ? 'ft/h' : 'm/h'); }
      case 'pressure': {
        const b = has(n) ? String(n) : '--', t = D.pressureTrend;
        return out(b + ' hPa', b, 'hPa', undefined, has(t) ? (t > 0 ? 'rising' : t < 0 ? 'falling' : 'steady') : '');
      }
      case 'date': { const wd = WEEKDAYS[M.weekday], d = String(M.day); return out(wd + ' ' + d, wd, d, undefined, '', [d, wd]); }
      case 'weekday': { const v = WEEKDAYS[M.weekday]; return out(v, v, ''); }
      case 'day': { const v = String(M.day); return out(v, v, ''); }
      case 'month': { const v = MONTHS[M.month - 1]; return out(v, v, ''); }
      case 'week': return out('week ' + M.week, String(M.week), 'week');
      case 'seconds': { const v = ctx.raised && ctx.seconds ? ':' + pad(M.second) : ''; return out(v, v, ''); }
      case 'ampm': { const v = ctx.h12 ? (M.minute < 720 ? 'AM' : 'PM') : ''; return out(v, v, ''); }
      case 'sunrise': return sunEvent(true);
      case 'sunset': return sunEvent(false);
      case 'sun': return sunEvent(!ctx.day);
      case 'light': {
        const at = ctx.day ? D.sunset : D.sunrise, label = ctx.day ? 'light' : 'to sun';
        let b = '--';
        if (has(at)) { const left = mod(at - M.minute, 1440); b = left < 60 ? left + 'm' : Math.floor(left / 60) + 'h' + pad(left % 60); }
        return out(b + ' ' + label, b, label, b, label);
      }
      case 'weather': case 'temperature': {
        const t = deg(D.temperature), sky = D.weather || '';
        return out(word === 'weather' && sky ? t + ' ' + sky : t, t, sky, t, sky);
      }
      case 'rain': { const b = has(n) ? n + '%' : '--'; return out(b + ' rain', b, 'rain', b, 'rain'); }
      case 'wind': {
        const mph = !(D.units && D.units.distance === 'km');
        const b = has(D.wind) ? String(Math.round(D.wind * (mph ? 2.23694 : 3.6))) : '--', unit = mph ? 'mph' : 'km/h';
        return out(b + ' ' + unit, b, unit);
      }
      case 'event': {
        const e = D.event;
        if (!e || !has(e.at)) return out('--', '--', '', '--', '', ['--', 'next']);
        const t = clock(e.at, ctx.h12), name = e.name || '';
        return Object.assign(out(name || t, t, name, t, name, [t, 'next']), { short: 'next' });
      }
      case 'messages': case 'alarms': {
        const b = has(n) ? String(n) : '--', label = word === 'messages' ? 'new' : n === 1 ? 'alarm' : 'alarms';
        return out(b + ' ' + (word === 'messages' ? (n === 1 ? 'message' : 'messages') : label), b, label);
      }
      case 'words': { const v = D.words || ''; return out(v, v, ''); }
      case 'moon': { const v = Math.round((1 - Math.cos(2 * Math.PI * phase(M))) * 50) + '%'; return out('Moon ' + v, v, 'moon'); }
      case 'zone': {
        const z = D.zone;
        if (!z || !has(z.offset)) return out('--', '--', '');
        const t = clock(M.minute - (D.utcOffset || 0) + z.offset, ctx.h12);
        return out(z.name + ' ' + t, t, z.name, t, z.name);
      }
      case 'none': return out('', '', '');
      default: {
        const h = /^home[1-8]$/.test(word) && D.home && D.home[+word[4] - 1];
        if (!h) return out('--', '--', '');
        return Object.assign(out(h.name + ' ' + h.value, h.name, h.value, h.name, h.value, [h.value, h.name]), { brief: h.value });
      }
    }
  }

  // ------------------------------------------------------------------ the sky
  const dayOfYear = (M) => [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334][M.month - 1] + M.day;
  /** 0 new, 0.25 first quarter, 0.5 full: days since the new moon of 6 January 2000, over the mean month. */
  function phase(M) {
    const days = Math.floor(Date.UTC(M.year || 2026, M.month - 1, M.day, 12) / 86400000) - Math.floor(Date.UTC(2000, 0, 6, 12) / 86400000);
    return mod(days - 0.26, 29.530588) / 29.530588;
  }
  /** the moon at (x, y): lit part white on either ground. */
  function moon(cv, x, y, r, ctx) {
    const lit = ctx.black ? INK : PAPER, dim = ctx.black ? PAPER : INK, p = phase(ctx.moment);
    cv.circle(x, y, r, dim);
    for (let dy = -r; dy <= r; dy++) {
      const h = Math.floor(Math.sqrt((r + 0.4) * (r + 0.4) - dy * dy)), t = rnd(h * Math.cos(2 * Math.PI * p));
      const a = p < 0.5 ? t : -h, b = p < 0.5 ? h : -t;
      if (b >= a) cv.rect(x + a, y + dy, b - a + 1, 1, lit);
    }
    // the seas: half-tone patches on the lit face
    if (r >= 12) for (const [dx, dy, s] of [[0.5, -0.38, 0.2], [0.62, -0.05, 0.16], [0.46, 0.34, 0.12], [-0.42, -0.3, 0.24], [-0.18, -0.5, 0.14], [-0.35, 0.2, 0.18], [0.12, 0.55, 0.09]]) {
      const cx = x + rnd(dx * r), cy = y + rnd(dy * r), q = Math.max(2, rnd(s * r));
      for (let j = -q; j <= q; j++) for (let i = -q; i <= q; i++)
        if (i * i + j * j <= q * q && ((cx + i + cy + j) & 1) && cv.bits[(cy + j) * W + cx + i] === lit) cv.px(cx + i, cy + j, dim);
    }
    cv.arc(x, y, r, 0, 360, 1, INK);
  }

  // ------------------------------------------------------------------ hands
  /** a hand of `style` from the centre towards `deg`; `edge` first clears that many pixels around it. */
  function hand(cv, cx, cy, deg, len, w, tail, style, edge, c) {
    const paper = c === INK ? PAPER : INK, a = deg * Math.PI / 180, ux = Math.sin(a), uy = -Math.cos(a);
    const at = (l, s) => [rnd(cx + ux * l - uy * s), rnd(cy + uy * l + ux * s)];
    const h = w / 2;
    const shape = style === 'taper' ? [at(-tail, -h / 2), at(len * 0.2, -h), at(len, 0), at(len * 0.2, h), at(-tail, h / 2)]
      : style === 'open' ? [at(-tail, -h), at(len - w, -h), at(len, 0), at(len - w, h), at(-tail, h)]
        : [at(-tail, -h), at(len, -h), at(len, h), at(-tail, h)];
    const stroke = (pts, pen, col) => { for (let i = 0; i < pts.length; i++) cv.line(...pts[i], ...pts[(i + 1) % pts.length], pen, col); };
    if (style === 'line' || !style) {
      if (edge) cv.line(...at(-tail, 0), ...at(len, 0), w + 2 * edge, paper);
      return cv.line(...at(-tail, 0), ...at(len, 0), w, c);
    }
    if (edge) stroke(shape, 2 * edge + 1, paper);
    if (style === 'outline' || style === 'open') { cv.polygon(shape, paper); stroke(shape, 1, c); }
    else { cv.polygon(shape, c); stroke(shape, 1, c); }
    if (style === 'open') { const root = [at(-tail, -h), at(len * 0.45, -h), at(len * 0.45, h), at(-tail, h)]; cv.polygon(root, c); stroke(root, 1, c); }
  }

  // ------------------------------------------------------------------ choices
  const isText = (ref) => typeof ref === 'object';
  /** the elements with every slot replaced by the chosen value word; `slots[i]` names the slots element i uses. */
  function resolve(design, choices) {
    const slots = design.slots || {};
    const pick = (name) => (slots[name].of.includes(choices[name]) ? choices[name] : slots[name].of[0]);
    return design.elements.map((el) => {
      if (el.of === undefined) return { el, refs: [], slots: [] };
      const used = [];
      const refs = [].concat(el.of).map((ref) => {
        if (isText(ref) || !slots[ref]) return ref;
        used.push(ref);
        return pick(ref);
      });
      return { el, refs, slots: used };
    });
  }
  function settings(design, choices) {
    return {
      black: (choices.ground || design.ground || 'white') === 'black',
      h12: (choices.hours || 12) === 12,
      seconds: choices.seconds !== false,
    };
  }

  // ------------------------------------------------------------------ elements
  function battery(cv, x, y, pct, c) {
    for (const [i, j, w, h] of [[-9, -4, 16, 1], [-9, 4, 16, 1], [-9, -4, 1, 9], [6, -4, 1, 9], [7, -1, 2, 3], [-7, -2, Math.max(1, rnd(12 * pct / 100)), 5]])
      cv.rect(x + i, y + j, w, h, c);
  }
  /** the string of a text or time element: several values joined with a space. */
  /** a `head` with no `sub` row of the same values under it: the name of a house entry has no row of its own there */
  const alone = (e, elements) => e.form === 'head' && !elements.some((o) => o.draw === 'text' && o.form === 'sub' && String(o.of) === String(e.of));
  /**
   * What a text element says, before cutting: several values joined with a space. Where name and state of a house entry
   * share the line (a `line`, or a head that is alone), one too long for its place goes by its state.
   */
  function written(font, e, refs, ctx, lone) {
    const form = e.form || 'line', say = (brief) => {
      const s = refs.map((ref) => {
        if (isText(ref)) return ref.text;
        const v = value(ref, ctx);
        if (v.brief === undefined || !(form === 'line' || lone)) return v[form];
        return brief ? v.brief : v.line;
      }).filter((word) => word !== '').join(' ');
      return e.caps ? s.toUpperCase() : s;
    };
    const full = say(false);
    return e.fit && textWidth(font, full) > e.fit ? say(true) : full;
  }
  function fitted(font, s, max, fallback) {
    if (!max || textWidth(font, s) <= max) return s;
    if (fallback && textWidth(font, fallback) <= max) return fallback;
    const c = [...s];
    let cut = s;
    while (c.length > 1) { c.pop(); cut = c.join('').trimEnd() + '…'; if (textWidth(font, cut) <= max) break; }
    return cut;
  }
  const measure = (word) => (RANGE[word] ? word : 'pulse');

  function sample(ctx, what, minute) {
    const h = ctx.data.history && ctx.data.history[what];
    const v = h ? h[Math.floor(mod(minute, 1440) / 10)] : null;
    return has(v) ? v : null;
  }

  const DRAWERS = {
    line(cv, e, ctx, c, grow) {
      const [x0, y0] = e.from, [x1, y1] = e.to, w = (e.width || 1) + grow;
      if (!e.dots) return cv.line(x0, y0, x1, y1, w, c);
      const len = Math.hypot(x1 - x0, y1 - y0), n = Math.floor(len / e.dots);
      for (let k = 0; k <= n; k++) {
        const t = len ? k * e.dots / len : 0;
        cv.rect(rnd(x0 + (x1 - x0) * t) - (w >> 1), rnd(y0 + (y1 - y0) * t) - (w >> 1), w, w, c);
      }
    },
    arc(cv, e, ctx, c, grow) {
      const [x, y] = e.at, w = (e.width || 1) + grow;
      if (!e.dots) return cv.arc(x, y, e.radius, e.from, e.to, w, c);
      const sweep = e.to - e.from >= 360 ? 360 : mod(e.to - e.from, 360), step = e.dots * 180 / (Math.PI * e.radius);
      for (let a = 0; a <= sweep + 1e-6 && a < 359.999; a += step) {
        const [px, py] = polar(x, y, e.radius, e.from + a);
        cv.rect(px - (w >> 1), py - (w >> 1), w, w, c);
      }
    },
    disc(cv, e, ctx, c, grow) {
      const [x, y] = e.at;
      if (e.width) cv.arc(x, y, e.radius, 0, 360, e.width + grow, c);
      else cv.circle(x, y, e.radius + (grow >> 1), c);
    },
    box(cv, e, ctx, c, grow) {
      const [x, y] = e.at, [w, h] = e.size, g = grow >> 1;
      if (!e.width) return cv.rect(x - g, y - g, w + grow, h + grow, c);
      DRAWERS.shape(cv, { points: [[x, y], [x + w - 1, y], [x + w - 1, y + h - 1], [x, y + h - 1]], width: e.width }, ctx, c, grow);
    },
    shape(cv, e, ctx, c, grow) {
      const p = e.points, w = (e.width || 0) + grow;
      if (!e.width) cv.polygon(p, c);
      if (w) for (let i = 0; i < p.length; i++) cv.line(...p[i], ...p[(i + 1) % p.length], w, c);
    },
    picture(cv, e, ctx, c, grow) {
      const [x, y] = e.at, [w, h] = e.size;
      if (grow) cv.rect(x - (grow >> 1), y - (grow >> 1), w + grow, h + grow, c === INK ? PAPER : INK);
      for (let j = 0; j < h; j++) {
        const row = e.rows[j] || '';
        for (let i = 0; i < w; i++) if ((parseInt(row[i >> 2] || '0', 16) >> (3 - (i & 3))) & 1) cv.px(x + i, y + j, c);
      }
    },
    text(cv, e, ctx, c, grow, r) {
      const font = ctx.fonts[e.font], form = e.form || 'line';
      const fallback = form === 'small' && r.refs.length === 1 && !isText(r.refs[0]) ? value(r.refs[0], ctx).short : undefined;
      const s = fitted(font, written(font, e, r.refs, ctx, r.lone), e.fit, fallback);
      const w = textWidth(font, s), [ax, ay] = e.at;
      const x = e.align === 'left' ? ax : e.align === 'right' ? ax - w : ax - Math.floor(w / 2), y = ay - Math.floor(font.lineHeight / 2);
      r.box = [x, y + 4, w, font.lineHeight - 8];
      if (!s) return;
      if (grow) cv.rect(x - (grow >> 1), r.box[1] - (grow >> 1), w + grow, r.box[3] + grow, c === INK ? PAPER : INK);
      drawText(cv, font, x, y, s, c);
    },
    time(cv, e, ctx, c, grow, r) {
      const font = ctx.fonts[e.font], [h, m] = clock(ctx.moment.minute, ctx.h12).split(':');
      const s = e.part === 'hours' ? h : e.part === 'minutes' ? m : h + ':' + m;
      const w = textWidth(font, s), [ax, ay] = e.at;
      const x = e.align === 'left' ? ax : e.align === 'right' ? ax - w : ax - Math.floor(w / 2), y = ay - Math.floor(font.lineHeight / 2);
      r.box = [x, y, w, font.lineHeight];
      if (grow) cv.rect(x - (grow >> 1), y - (grow >> 1), w + grow, font.lineHeight + grow, c === INK ? PAPER : INK);
      drawText(cv, font, x, y, s, c);
    },
    hands(cv, e, ctx, c, grow) {
      const [x, y] = e.at, m = ctx.moment.minute % 60, h = Math.floor(ctx.moment.minute / 60) % 12, edge = grow >> 1, tail = e.tail || 0;
      hand(cv, x, y, (h + m / 60) * 30, e.length[0], e.width[0], tail, e.style, edge, c);
      hand(cv, x, y, m * 6, e.length[1], e.width[1], tail, e.style, edge, c);
      if (e.seconds && ctx.raised && ctx.seconds) hand(cv, x, y, ctx.moment.second * 6, e.length[1], 1, tail + 4, 'line', 0, c);
      if (e.hub) { cv.circle(x, y, e.hub, c); cv.circle(x, y, 1, c === INK ? PAPER : INK); }
    },
    icon(cv, e, ctx, c, grow, r) {
      const name = e.icon || SYMBOL[r.refs[0]] || 'sun';         // the sun for a value without a symbol, as in the bytes
      const [x, y] = e.at;
      r.box = [x - 4, y - 4, 9, 9];
      if (grow) cv.rect(x - 4 - (grow >> 1), y - 4 - (grow >> 1), 9 + grow, 9 + grow, c === INK ? PAPER : INK);
      drawText(cv, ctx.fonts.icons, x - 4, y - 4, String.fromCharCode(97 + ICONS.indexOf(name)), c);
    },
    window(cv, e, ctx, c, grow, r) {
      const word = r.refs[0], F = ctx.fonts;
      if (e.style === 'invert') c = c === INK ? PAPER : INK;
      const paper = c === INK ? PAPER : INK;
      cv.circle(144, 31, 32, paper);
      r.box = [112, 0, 64, 64];
      if (word === 'none') return;
      if (word === 'moon') return moon(cv, 144, 31, 26, ctx);
      if (word === 'zone' || word === 'seconds') {
        // The window is 62 wide, so its middle lies between two pixels: marks of even size stand exactly around it.
        for (const [x, y, w, h] of [[142, 4, 4, 6], [142, 52, 4, 6], [117, 29, 6, 4], [165, 29, 6, 4]]) cv.rect(x, y, w, h, c);
        for (const [x, y] of [[13, 22], [22, 13]]) for (const [i, j] of [[x, y], [-x, y], [x, -y], [-x, -y]]) cv.rect(143 + i, 30 + j, 2, 2, c);
        if (word === 'seconds') {
          if (ctx.raised && ctx.seconds) { hand(cv, 144, 31, ctx.moment.second * 6, 21, 2, 7, 'line', 0, c); cv.circle(144, 31, 3, c); }
          else centred(cv, F.b30, 144, 31, String(ctx.moment.day), c);
          return;
        }
        const z = ctx.data.zone;
        if (!z) return;
        const t = mod(ctx.moment.minute - (ctx.data.utcOffset || 0) + z.offset, 1440);
        centred(cv, F.s, 144, 44, fitted(F.s, z.name.slice(0, 3).toUpperCase(), 40), c);
        hand(cv, 144, 31, t / 2, 13, 4, 3, 'baton', 1, c);
        hand(cv, 144, 31, (t % 60) * 6, 21, 2, 3, 'line', 1, c);
        cv.circle(144, 31, 2, c);
        return;
      }
      const [big, small] = value(word, ctx).window;
      // the largest font that fits; b30 has digits and a few signs only. A long word of the house is cut in m
      const narrow = [...big].every((ch) => F.b30.glyphs[ch]) && textWidth(F.b30, big) <= 44;
      const font = narrow ? F.b30 : textWidth(F.l, big) <= 54 ? F.l : F.m;
      // Number and word stand around the middle: a wide number lower, where the window is wider, one without a word alone
      const y = !small ? 28 : narrow ? 23 : 25, below = narrow ? 43 : 44;
      centred(cv, font, 144, y, font === F.m ? fitted(F.m, big, 54) : big, c);
      const icon = word === 'pulse' ? 'heart' : ['sun', 'sunrise', 'sunset'].includes(word) ? 'sun' : null;
      if (word === 'battery') battery(cv, 144, below, has(ctx.data.battery) ? Math.round(ctx.data.battery) : 0, c);
      else if (icon) {
        const w = textWidth(F.s, small) + 10;
        drawText(cv, F.icons, Math.floor(144 - w / 2 + 3.5) - 4, below - 3, String.fromCharCode(97 + ICONS.indexOf(icon)), c);
        drawText(cv, F.s, Math.floor(144 - w / 2 + 10.5), below - Math.floor(F.s.lineHeight / 2), small, c);
      } else centred(cv, F.s, 144, below, fitted(F.s, small, 50), c);
    },
    gauge(cv, e, ctx, c, grow, r) {
      const [x, y] = e.at, word = r.refs[0], v = ctx.data[word];
      const [lo, hi] = word === 'steps' && ctx.data.stepGoal ? [0, ctx.data.stepGoal] : RANGE[word] || [0, 100];
      const sweep = e.to - e.from >= 360 ? 360 : mod(e.to - e.from, 360);
      cv.arc(x, y, e.radius, e.from, e.to, 1, c);
      if (e.needle) {
        if (has(v)) hand(cv, x, y, e.from + sweep * clamp((v - lo) / (hi - lo)), e.radius - 3, e.width, 6, 'taper', 1, c);
        cv.circle(x, y, 3, c);
      } else if (has(v)) { const a = Math.round(sweep * clamp((v - lo) / (hi - lo))); if (a) cv.arc(x, y, e.radius, e.from, e.from + a, e.width, c); }
      r.box = [x - e.radius, y - e.radius, 2 * e.radius, 2 * e.radius];
    },
    ring(cv, e, ctx, c, grow, r) {
      const [cx, cy] = e.at, now = ctx.moment.minute, past = 1440 - 4 * e.ahead, what = ['energy', 'stress'].includes(r.refs[0]) ? r.refs[0] : 'pulse', [lo, hi] = RANGE[what];   // the watch keeps a day of these
      for (let t = (Math.floor((now - past) / e.every) + 1) * e.every; t <= now + 4 * e.ahead; t += e.every) {
        const mid = t - (e.every >> 1), a = (mid - now) / 4;
        let sum = 0, n = 0;
        if (mid <= now) for (let s = t - e.every; s < t; s += 10) { const v = sample(ctx, what, s); if (v !== null) { sum += v; n++; } }
        const [x, y] = polar(cx, cy, e.radius, a);
        if (!n) { cv.rect(x - 1, y - 1, 2, 2, c); continue; }
        cv.line(x, y, ...polar(cx, cy, e.radius + 2 + rnd((e.length - 2) * clamp((sum / n - lo) / (hi - lo))), a), e.width + grow, c);
      }
    },
    span(cv, e, ctx, c, grow, r) {
      const [x, y] = e.at, D = ctx.data, now = ctx.moment.minute, past = 1440 - 4 * e.ahead;
      const [from, to] = r.refs[0] === 'sleep' ? [D.sleep && D.sleep.from, D.sleep && D.sleep.to] : [D.sunrise, D.sunset];
      if (!has(from) || !has(to)) return;
      for (let d = -1; d <= 1; d++) {
        const a = Math.max(from + d * 1440, now - past), b = Math.min((to > from ? to : to + 1440) + d * 1440, now + 4 * e.ahead);
        const a0 = rnd((a - now) / 4 + 1.5), a1 = rnd((b - now) / 4 - 1.5);
        if (b - a > 8 && a1 > a0) cv.arc(x, y, e.radius, a0, a1, e.width + grow, c);
      }
    },
    graph(cv, e, ctx, c, grow, r) {
      const [ox, oy] = e.at, [w, h] = e.size, what = r.refs[0] in GRAPH_RANGE ? r.refs[0] : 'pulse';
      const step = Math.floor(e.hours * 60 / 16), width = e.width + grow, pts = [];
      r.box = [ox, oy - 4, w, h + 8];
      const vals = [];
      for (let i = 0; i <= 16; i++) vals.push(i === 16 ? ctx.data[what] : sample(ctx, what, ctx.moment.minute - (16 - i) * step));
      let [lo, hi] = GRAPH_RANGE[what] || [Infinity, -Infinity];
      if (!GRAPH_RANGE[what]) {
        // pressure: the range of what is shown, at least 8 hPa tall
        for (const v of vals) if (has(v)) { lo = Math.min(lo, Math.floor(v) - 1); hi = Math.max(hi, Math.ceil(v) + 1); }
        if (hi - lo < 8) { lo -= (8 - (hi - lo)) >> 1; hi = lo + 8; }
      }
      for (let i = 0; i <= 16; i++) {
        const v = vals[i];
        pts.push(has(v) ? [rnd(ox + (w - 1) * i / 16), rnd(oy + h - 1 - (h - 1) * clamp((v - lo) / (hi - lo)))] : null);
      }
      const style = e.style || 'line';
      if (style === 'bars') {
        const bw = Math.floor((w - 1) / 16) - 1;
        for (const p of pts) if (p) cv.rect(p[0] - (bw >> 1), p[1], bw, oy + h - p[1], c);
      } else if (style === 'area') {
        for (let i = 0; i < 16; i++) {
          const a = pts[i], b = pts[i + 1];
          if (a && b) for (let x = a[0]; x <= b[0]; x++) { const y = rnd(a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0])); cv.rect(x, y, 1, oy + h - y, c); }
        }
      } else {
        for (let i = 0; i < 16; i++) {
          const p1 = pts[i], p2 = pts[i + 1];
          if (!p1 || !p2) continue;
          const p0 = pts[i - 1] || p1, p3 = pts[i + 2] || p2;
          let last = p1;
          for (let j = 1; j <= 4; j++) {
            const u = j / 4, u2 = u * u, u3 = u2 * u;
            const q = [0, 1].map((k) => rnd(0.5 * (2 * p1[k] + (p2[k] - p0[k]) * u + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * u2 + (3 * p1[k] - p0[k] - 3 * p2[k] + p3[k]) * u3)));
            cv.line(...last, ...q, width, c);
            last = q;
          }
          if (i === 15 || !pts[i + 2]) cv.rect(p2[0] - (width >> 1), p2[1] - (width >> 1), width, width, c);
        }
      }
      let newest = null;
      for (const p of pts) if (p) newest = p;
      if (e.mark && newest) {
        cv.circle(...newest, 8, c === INK ? PAPER : INK);
        cv.circle(...newest, 5, c);
        if (ctx.raised && ctx.moment.second % 2) cv.circle(...newest, 2, c === INK ? PAPER : INK);
      }
    },
    sun(cv, e, ctx, c, grow, r) {
      const [x, y] = e.at, [w, h] = e.size, D = ctx.data, now = ctx.moment.minute, paper = c === INK ? PAPER : INK;
      if (!has(D.sunrise) || !has(D.sunset)) return;
      const from = ctx.day ? D.sunrise : D.sunset, to = ctx.day ? D.sunset : D.sunrise, p = mod(now - from, 1440) / mod(to - from, 1440);
      const P = (u) => [rnd(x + w * u), rnd(y - h * Math.sin(Math.PI * u))];
      let last = P(0);
      for (let k = 1; k / 32 < p; k++) { const q = P(k / 32); cv.line(...last, ...q, e.width, c); last = q; }
      cv.line(...last, ...P(p), e.width, c);
      for (let u = p + 0.06; u < 0.995; u += 0.047) { const [a, b] = P(u); cv.rect(a - 1, b - 1, 2, 2, c); }
      const [sx, sy] = P(p);
      cv.circle(sx, sy, 9, paper);
      cv.circle(sx, sy, 6, c);
      if (!ctx.day) cv.circle(sx + 4, sy - 2, 5, paper);
      if (e.times) {
        const font = ctx.fonts[e.times];
        centred(cv, font, x + 8, y + 12, clock(from, ctx.h12), c);
        centred(cv, font, x + w - 8, y + 12, clock(to, ctx.h12), c);
      }
      r.box = [x, y - h, w, h + 20];
    },
  };

  Object.assign(DRAWERS, {
    marks(cv, e, ctx, c, grow) {
      const [x, y] = e.at, from = e.from || 0, range = e.to === undefined ? 360 : mod(e.to - from, 360) || 360;
      const step = range === 360 ? 360 / e.count : range / (e.count - 1);
      for (let i = 0; i < e.count; i++) {
        if (e.skip && i % e.skip === 0) continue;
        const a = from + i * step;
        if (e.style === 'dot') cv.circle(...polar(x, y, e.radius, a), e.width, c);
        else cv.line(...polar(x, y, e.radius - e.length, a), ...polar(x, y, e.radius, a), e.width + grow, c);
      }
    },
    path(cv, e, ctx, c, grow) {
      const p = e.points, w = (e.width || 1) + grow;
      for (let i = 0; i + 1 < p.length; i++) {
        if (!e.dots) { cv.line(...p[i], ...p[i + 1], w, c); continue; }
        const [x0, y0] = p[i], [x1, y1] = p[i + 1], len = Math.hypot(x1 - x0, y1 - y0);
        for (let d = 0; d < len; d += e.dots) cv.rect(rnd(x0 + (x1 - x0) * d / len) - (w >> 1), rnd(y0 + (y1 - y0) * d / len) - (w >> 1), w, w, c);
      }
    },
    moon(cv, e, ctx, c, grow, r) {
      const [x, y] = e.at;
      moon(cv, x, y, e.radius, ctx);
      r.box = [x - e.radius, y - e.radius, 2 * e.radius, 2 * e.radius];
    },
    orb(cv, e, ctx, c, grow, r) {
      const [x, y] = e.at, [w, h] = e.size, D = ctx.data, now = ctx.moment.minute, paper = c === INK ? PAPER : INK;
      const rise = has(D.sunrise) ? D.sunrise : 360, set = has(D.sunset) ? D.sunset : 1080;
      const p = mod(now - (ctx.day ? rise : set), 1440) / mod(ctx.day ? set - rise : rise - set, 1440);
      const sx = rnd(x + w * p), sy = rnd(y - h * Math.sin(Math.PI * p)), R = e.radius;
      cv.circle(sx, sy, R + 3, paper);
      if (ctx.day) {
        cv.circle(sx, sy, R - 1, c);
        for (let i = 0; i < 8; i++) cv.line(...polar(sx, sy, R + 2, i * 45), ...polar(sx, sy, R + 6, i * 45), 2, c);
      } else moon(cv, sx, sy, R + 1, ctx);
      r.box = [x, y - h, w, h];
    },
    week(cv, e, ctx, c) {
      const [x, y] = e.at, font = ctx.fonts[e.font], today = (ctx.moment.weekday + 6) % 7;
      ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'].forEach((d, i) => {
        const cx = x + (i - 3) * e.step;
        if (i === today) cv.rect(cx - (e.step >> 1) + 1, y - 8, e.step - 1, 17, c);
        centred(cv, font, cx, y, d, i === today ? (c === INK ? PAPER : INK) : c);
      });
    },
    daybar(cv, e, ctx, c) {
      const [x, y] = e.at, [w, h] = e.size, D = ctx.data, paper = c === INK ? PAPER : INK;
      const rise = has(D.sunrise) ? D.sunrise : 360, set = has(D.sunset) ? D.sunset : 1080;
      const up = rnd(w * rise / 1440), down = rnd(w * set / 1440);
      cv.rect(x, y, w, 1, c); cv.rect(x, y + h - 1, w, 1, c); cv.rect(x, y, 1, h, c); cv.rect(x + w - 1, y, 1, h, c);
      cv.rect(x + up, y, down - up, h, c);
      for (let j = y + 1; j < y + h - 1; j++) for (let i = x + 1; i < x + w - 1; i++)
        if ((i < x + up || i >= x + down) && (i + j) % 3 === 0) cv.px(i, j, c);
      const now = x + rnd((w - 1) * ctx.moment.minute / 1440);
      cv.rect(now - 2, y - 3, 5, h + 6, paper);
      cv.rect(now - 1, y - 3, 3, h + 6, c);
    },
    map(cv, e, ctx, c) {
      // a flat world, 80 N to 56 S; the night half is drawn dim
      const [ox, oy] = e.at, [w, h] = e.size, M = ctx.moment, D = Math.PI / 180;
      const utc = M.minute - (ctx.data.utcOffset || 0), sunLon = (720 - utc) / 4;
      const decl = -23.44 * D * Math.cos(2 * Math.PI * (dayOfYear(M) + 10) / 365);
      const east = Array.from({ length: w }, (_, i) => Math.cos(((i + 0.5) * 360 / w - 180 - sunLon) * D));
      for (let j = 0; j < h; j++) {
        const lat = (80 - 136 * (j + 0.5) / h) * D, s = Math.sin(lat) * Math.sin(decl), k = Math.cos(lat) * Math.cos(decl), row = e.rows[j] || '';
        for (let i = 0; i < w; i++) {
          const land = (parseInt(row[i >> 2] || '0', 16) >> (3 - (i & 3))) & 1, night = s + k * east[i] < 0;
          if (land ? !night || (i + j) % 2 === 0 : night && i % 4 === 0 && j % 4 === (i % 8 ? 2 : 0)) cv.px(ox + i, oy + j, c);
        }
      }
    },
  });

  function visibleNow(when, ctx) {
    if (!when) return true;
    const D = ctx.data, m = ctx.moment.minute, rise = has(D.sunrise) ? D.sunrise : 360, set = has(D.sunset) ? D.sunset : 1080;
    switch (when) {
      case 'rest': return !ctx.raised;
      case 'raised': return ctx.raised;
      case 'day': return ctx.day;
      case 'night': return !ctx.day;
      case 'away': return ctx.away;
      case 'dawn': return m >= rise - 45 && m < rise + 90;
      case 'dusk': return m >= set - 90 && m < set + 45;
      case 'noon': return m >= rise + 90 && m < set - 90;
      case 'dark': return m >= set + 45 || m < rise - 45;
      case 'falling': return D.pressureTrend < 0;
      default: return true;
    }
  }

  /**
   * input: {fonts, choices: {slot: word, ground, hours, seconds}, data, moment: {minute, second, weekday, day, month, week},
   * state: {raised, away}}. Returns {bits (176 x 176, 1 = ink), black (ground), zones: [{slot, x, y, w, h, round}]}.
   */
  function render(design, input) {
    const choices = input.choices || {}, state = input.state || {}, set = settings(design, choices);
    const data = input.data, M = input.moment, cv = Canvas();
    const day = has(data.sunrise) && has(data.sunset) ? M.minute >= data.sunrise && M.minute < data.sunset : M.minute >= 360 && M.minute < 1080;
    const ctx = { fonts: input.fonts, data, moment: M, h12: set.h12, seconds: set.seconds, raised: !!state.raised, away: !!state.away, day, black: set.black };
    const low = has(data.battery) && data.battery <= LOW;
    const zones = [];
    for (const r of resolve(design, choices)) {
      const e = r.el;
      if (!visibleNow(e.when, ctx)) continue;
      r.lone = alone(e, design.whole || design.elements);        // `whole`: all of them, when only some are drawn
      const c = e.paper ? PAPER : INK;
      if (e.low && low) {
        const [x, y] = e.at, pct = Math.round(data.battery), font = ctx.fonts[e.font || 's'], s = pct + '%';
        const top = y - Math.floor(font.lineHeight / 2);
        if (e.low === true) { battery(cv, x - 14, y, pct, c); drawText(cv, font, x - 1, top, s, c); }
        else if (e.low === 'icon') battery(cv, x, y, pct, c);
        else centred(cv, font, x, y, s, c);
        // the symbol is 18 x 9 around its place, the percentage starts one pixel left of `x` or stands around it
        const tall = [top + 4, font.lineHeight - 8], w = textWidth(font, s);
        r.box = e.low === true ? [x - 23, tall[0], 22 + w, tall[1]] : e.low === 'icon' ? [x - 9, y - 4, 18, 9] : [x - Math.floor(w / 2), tall[0], w, tall[1]];
      } else {
        const draw = DRAWERS[e.draw];
        r.round = ['window', 'gauge', 'moon'].includes(e.draw);
        if (e.edge && ['line', 'arc', 'disc', 'box', 'shape'].includes(e.draw)) draw(cv, e, ctx, c === INK ? PAPER : INK, 2 * e.edge, r);
        draw(cv, e, ctx, c, e.edge && !['line', 'arc', 'disc', 'box', 'shape'].includes(e.draw) ? 2 * e.edge : 0, r);
      }
      if (r.slots.length && r.box) for (const slot of r.slots) zones.push(zone(slot, r.box, r.round));
    }
    return { bits: cv.bits, black: set.black, zones: merge(zones) };
  }

  /**
   * Where a value stands, for the phone to outline and to touch: what is drawn there and AIR pixels on every side. It is
   * never moved to fit the display, or it would no longer lie around its value. In the round window it is the ring that the
   * watch has there (centre 144, 31).
   */
  function zone(slot, [x, y, w, h], round) {
    if (round && Math.hypot(x + w / 2 - 144, y + h / 2 - 31) < 3) return { slot, x: 111.5, y: -1.5, w: 65, h: 65, round };
    const more = round ? 1 : 0;         // a circle around a pixel is as wide as its two radii and that pixel
    return { slot, x: x - AIR, y: y - AIR, w: w + more + 2 * AIR, h: h + more + 2 * AIR, round };
  }
  /** the boxes of one slot that touch become one. */
  function merge(zones) {
    const out = [];
    for (const z of zones) {
      const o = out.find((a) => a.slot === z.slot && a.x <= z.x + z.w && z.x <= a.x + a.w && a.y <= z.y + z.h && z.y <= a.y + a.h);
      if (!o) { out.push({ ...z }); continue; }
      const x = Math.min(o.x, z.x), y = Math.min(o.y, z.y);
      Object.assign(o, { w: Math.max(o.x + o.w, z.x + z.w) - x, h: Math.max(o.y + o.h, z.y + z.h) - y, x, y, round: o.round && z.round });
    }
    return out;
  }

  // ------------------------------------------------------------------ bytes (layout: header of tools/face.mjs)
  function utf8(s) {
    const out = [];
    for (const ch of s) {
      const c = ch.codePointAt(0);
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xc0 | c >> 6, 0x80 | c & 63);
      else if (c < 0x10000) out.push(0xe0 | c >> 12, 0x80 | c >> 6 & 63, 0x80 | c & 63);
      else out.push(0xf0 | c >> 18, 0x80 | c >> 12 & 63, 0x80 | c >> 6 & 63, 0x80 | c & 63);
    }
    return out;
  }
  function byte(n) { if (!(Number.isInteger(n) && n >= 0 && n < 256)) throw new Error(`${n} does not fit a byte`); return n; }
  const word16 = (n) => [(n >> 8) & 255, n & 255];
  const str = (s) => { const b = utf8(s); return [byte(b.length), ...b]; };
  const code = (table, key, what) => { const i = table.indexOf(key); if (i < 0) throw new Error(`unknown ${what} "${key}"`); return i; };
  const valueCode = (w) => { if (VALUES[w] === undefined) throw new Error(`unknown value "${w}"`); return VALUES[w]; };

  function fields(e, refs, texts) {
    const xy = (p) => [byte(p[0]), byte(p[1])];
    const angle = (a) => word16(mod(a, 360) || (a ? 360 : 0));
    switch (e.draw) {
      case 'line': return [...xy(e.from), ...xy(e.to), byte(e.width || 1), byte(e.dots || 0)];
      case 'arc': return [...xy(e.at), byte(e.radius), ...angle(e.from), ...angle(e.to), byte(e.width || 1), byte(e.dots || 0)];
      case 'disc': return [...xy(e.at), byte(e.radius), byte(e.width || 0)];
      case 'box': return [...xy(e.at), ...xy(e.size), byte(e.width || 0)];
      case 'shape': return [byte(e.width || 0), byte(e.points.length), ...e.points.flatMap(xy)];
      case 'picture': case 'map': {
        const r = rects(e.rows, ...e.size);
        return [...xy(e.at), ...xy(e.size), ...word16(r.length), ...r.flat()];
      }
      case 'marks': return [...xy(e.at), byte(e.radius), byte(e.length || 0), byte(e.width), byte(e.count), byte(e.skip || 0), code(MARKS, e.style || 'line', 'style'),
        ...angle(e.from || 0), ...angle(e.to === undefined ? (e.from || 0) + 360 : e.to)];
      case 'path': return [byte(e.width || 1), byte(e.dots || 0), byte(e.points.length), ...e.points.flatMap(xy)];
      case 'moon': return [...xy(e.at), byte(e.radius)];
      case 'orb': return [...xy(e.at), ...xy(e.size), byte(e.radius)];
      case 'week': return [...xy(e.at), byte(e.step), code(FONTS, e.font, 'font')];
      case 'daybar': return [...xy(e.at), ...xy(e.size)];
      case 'text': {
        const out = [...xy(e.at), code(ALIGN, e.align || 'center', 'align'), code(FONTS, e.font, 'font'), byte(e.fit || 0), code(FORMS, e.form || 'line', 'form') | (e.caps ? 128 : 0), refs.length];
        for (const ref of refs) {
          if (!isText(ref)) { out.push(valueCode(ref)); continue; }
          let i = texts.indexOf(ref.text);
          if (i < 0) i = texts.push(ref.text) - 1;
          out.push(255, i);
        }
        return out;
      }
      case 'time': return [...xy(e.at), code(ALIGN, e.align || 'center', 'align'), code(FONTS, e.font, 'font'), code(PARTS, e.part || 'all', 'part')];
      case 'hands': return [...xy(e.at), ...xy(e.length), ...xy(e.width), e.seconds ? 1 : 0, code(HANDS, e.style || 'line', 'style'), byte(e.tail || 0), byte(e.hub || 0)];
      case 'icon': return [...xy(e.at), code(ICONS, e.icon || SYMBOL[refs[0]] || 'sun', 'icon')];
      case 'window': return [valueCode(refs[0]), e.style === 'invert' ? 1 : 0];
      case 'gauge': return [valueCode(refs[0]), ...xy(e.at), byte(e.radius), ...angle(e.from), ...angle(e.to), byte(e.width), e.needle ? 1 : 0];
      case 'ring': return [valueCode(measure(refs[0])), ...xy(e.at), byte(e.radius), byte(e.length), byte(e.width), byte(e.every), ...word16(e.ahead)];
      case 'span': return [valueCode(refs[0]), ...xy(e.at), byte(e.radius), byte(e.width), ...word16(e.ahead)];
      case 'graph': return [valueCode(refs[0] in GRAPH_RANGE ? refs[0] : 'pulse'), ...xy(e.at), ...xy(e.size), byte(e.hours), byte(e.width), code(STYLES, e.style || 'line', 'style'), e.mark ? 1 : 0];
      case 'sun': return [...xy(e.at), ...xy(e.size), byte(e.width), e.times ? code(FONTS, e.times, 'font') : 255];
      default: throw new Error(`unknown element "${e.draw}"`);
    }
  }
  /** the 1 bits of a picture as [dx, dy, w, h]: the runs of each row, joined to the one above when it has the same dx
   *  and w. The watch fills these; going through bit rows takes it too long. */
  function rects(rows, w, h) {
    const all = [];
    let above = new Map();
    for (let y = 0; y < h; y++) {
      const row = rows[y] || '', here = new Map(), lit = (x) => x < w && (parseInt(row[x >> 2] || '0', 16) >> (3 - (x & 3))) & 1;
      for (let x = 0; x < w; x++) {
        if (!lit(x)) continue;
        let end = x + 1;
        while (lit(end)) end++;
        const key = x * 256 + end - x;
        let r = above.get(key);
        if (r) r[3]++; else all.push(r = [x, y, end - x, 1]);
        here.set(key, r);
        x = end;
      }
      above = here;
    }
    return all;
  }

  /** the design block's payload for these choices. */
  function encode(design, choices) {
    const set = settings(design, choices || {}), texts = [], records = [];
    for (const { el: e, refs } of resolve(design, choices || {})) {
      const low = e.low === true ? 1 : e.low === 'icon' ? 2 : e.low === 'value' ? 3 : 0;
      const when = code(WHEN, e.when || 'always', 'when');
      const f = Math.min(7, when) | (e.paper ? 8 : 0) | (low << 4) | (e.edge ? 64 : 0);
      const body = [code(DRAW, e.draw, 'element'), f, ...(e.edge ? [byte(e.edge)] : []), ...(when > 6 ? [when] : []), ...fields(e, refs, texts)];
      // a record longer than 255 bytes says 0 and then its length in two bytes
      if (body.length < 256) records.push(body.length, ...body);
      else records.push(0, ...word16(body.length), ...body);
    }
    const flags = (set.black ? 1 : 0) | (set.h12 ? 2 : 0) | (set.seconds ? 4 : 0);
    return new Uint8Array([byte(design.needs), byte(design.version), ...str(design.id), flags, byte(design.elements.length), ...records, byte(texts.length), ...texts.flatMap(str)]);
  }

  /** the values block's payload: what the phone knows and the watch does not. */
  function values(data) {
    const out = [];
    const add = (word, a, A, B, b) => {
      const flags = (has(a) ? 1 : 0) | (A ? 2 : 0) | (B ? 4 : 0) | (has(b) ? 8 : 0);
      if (!flags) return;
      const i16 = (n) => word16(Math.round(n) & 0xffff);
      out.push([VALUES[word], flags, ...(has(a) ? i16(a) : []), ...(A ? str(A) : []), ...(B ? str(B) : []), ...(has(b) ? i16(b) : [])]);
    };
    if (data.event) add('event', data.event.at, data.event.name);
    (data.home || []).slice(0, 8).forEach((h, i) => h && add('home' + (i + 1), null, h.name, h.value));
    add('words', null, data.words);
    if (data.zone) add('zone', data.zone.offset, data.zone.name);
    add('weather', data.temperature, data.weather);
    return new Uint8Array([out.length, ...out.flat()]);
  }

  /** the whole answer to the watch: magic, format, blocks. */
  function answer(design, choices, data) {
    const block = (type, payload) => [type.charCodeAt(0), ...word16(payload.length), ...payload];
    return new Uint8Array([78, 70, 1, ...(design ? block('D', encode(design, choices)) : []), ...(data ? block('V', values(data)) : [])]);
  }

  // ------------------------------------------------------------------ check
  const FIELDS = {
    line: ['from', 'to', 'width?', 'dots?'], arc: ['at', 'radius', 'from', 'to', 'width?', 'dots?'], disc: ['at', 'radius', 'width?'],
    box: ['at', 'size', 'width?'], shape: ['points', 'width?'], picture: ['at', 'size', 'rows'], text: ['of', 'font', 'at', 'align?', 'fit?', 'form?', 'caps?'],
    time: ['font', 'at', 'align?', 'part?'], hands: ['at', 'length', 'width', 'seconds?', 'style?', 'tail?', 'hub?'], icon: ['of?', 'icon?', 'at'], window: ['of', 'style?'],
    gauge: ['of', 'at', 'radius', 'from', 'to', 'width', 'needle?'], ring: ['of', 'at', 'radius', 'length', 'width', 'every', 'ahead'],
    span: ['of', 'at', 'radius', 'width', 'ahead'], graph: ['of', 'at', 'size', 'hours', 'width', 'style?', 'mark?'], sun: ['at', 'size', 'width', 'times?'],
    marks: ['at', 'radius', 'length?', 'width', 'count', 'skip?', 'style?', 'from?', 'to?'], path: ['points', 'width?', 'dots?'], moon: ['at', 'radius'],
    orb: ['at', 'size', 'radius'], week: ['at', 'step', 'font'], daybar: ['at', 'size'], map: ['at', 'size', 'rows'],
  };
  const COMMON = ['draw', 'when', 'paper', 'edge', 'low', 'art'];
  /** a list of what is wrong with a design (empty = fine). */
  function check(design, fonts) {
    const bad = [];
    if (design.face !== 1) bad.push('"face" must be 1');
    if (!/^[a-z0-9]+$/.test(design.id || '')) bad.push('"id" must be lower-case letters and digits');
    for (const k of ['version', 'needs']) if (!(design[k] >= 1 && design[k] <= 255)) bad.push(`"${k}" must be 1..255`);
    if (design.ground && !['white', 'black'].includes(design.ground)) bad.push('"ground" must be white or black');
    const slots = design.slots || {};
    for (const [name, slot] of Object.entries(slots)) {
      if (VALUES[name] !== undefined) bad.push(`slot "${name}" has the name of a value`);
      if (!Array.isArray(slot.of) || !slot.of.length) bad.push(`slot "${name}" needs "of"`);
      else for (const w of slot.of) if (VALUES[w] === undefined) bad.push(`slot "${name}": unknown value "${w}"`);
    }
    if (!Array.isArray(design.elements) || !design.elements.length || design.elements.length > 255) return bad.concat('"elements": 1..255 of them');
    design.elements.forEach((e, i) => {
      const at = `element ${i} (${e.draw})`;
      const spec = FIELDS[e.draw];
      if (!spec) return bad.push(`${at}: unknown "draw"`);
      for (const f of spec) if (!f.endsWith('?') && e[f] === undefined) bad.push(`${at}: needs "${f}"`);
      const known = COMMON.concat(spec.map((f) => f.replace('?', '')));
      for (const k of Object.keys(e)) if (!known.includes(k)) bad.push(`${at}: unknown field "${k}"`);
      for (const ref of e.of === undefined ? [] : [].concat(e.of)) {
        if (isText(ref)) { if (typeof ref.text !== 'string') bad.push(`${at}: "of" text missing`); }
        else if (!slots[ref] && VALUES[ref] === undefined) bad.push(`${at}: unknown value or slot "${ref}"`);
      }
      if (e.draw === 'text' && !TEXT_FONTS.includes(e.font)) bad.push(`${at}: font must be one of ${TEXT_FONTS}`);
      if (e.draw === 'time' && !TIME_FONTS.includes(e.font)) bad.push(`${at}: font must be one of ${TIME_FONTS}`);
      if (e.font && fonts && !fonts[e.font]) bad.push(`${at}: font "${e.font}" is not made`);
      if (e.draw === 'shape' && !(e.points && e.points.length >= 3 && e.points.length <= 24)) bad.push(`${at}: 3..24 points`);
      if (e.draw === 'path' && !(e.points && e.points.length >= 2 && e.points.length <= 120)) bad.push(`${at}: 2..120 points`);
      if (e.low !== undefined && ![true, 'icon', 'value'].includes(e.low)) bad.push(`${at}: "low" is true, "icon" or "value"`);
      if (e.low && !e.at) bad.push(`${at}: "low" needs "at"`);
    });
    if (!bad.length) try { encode(design, {}); } catch (err) { bad.push(err.message); }
    return bad;
  }

  globalThis.FaceEngine = {
    render, encode, values, answer, check, resolve, value, written, alone,
    VALUES, ICONS, textWidth,
    /** the icon a value brings with it, if it has one */
    symbol: (word) => SYMBOL[word],
    /** true where the glass hides the pixel */
    hidden: (x, y) => !VISIBLE[y * W + x],
  };
})();
