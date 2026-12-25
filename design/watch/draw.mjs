// node draw.mjs   Writes watch.svg, the watch from the front without what its display shows, and from it the app's picture
// (Resources/Assets.xcassets/WatchFront.imageset): 3 pixels a unit, 380 x 476 units. One unit is one pixel of the display,
// whose middle is 0, 0. Drawn from scratch: no photo, no maker's name, letters from strokes of our own.
import { writeFileSync } from 'node:fs';
import { start, sleep } from '../check/browser.mjs';

const HERE = new URL('./', import.meta.url).pathname;
const n = (v) => +v.toFixed(2);
const P = (r, a) => [n(r * Math.sin(a * Math.PI / 180)), n(-r * Math.cos(a * Math.PI / 180))];     // a: degrees, clockwise from the top
const poly = (points, close = true) => 'M' + points.map((p) => p.map(n).join(' ')).join('L') + (close ? 'Z' : '');
const arc = (r, a, b, first = 'M') => { const [x, y] = P(r, a), [u, v] = P(r, b), far = Math.abs(b - a) > 180 ? 1 : 0; return `${first}${x} ${y}A${r} ${r} 0 ${far} ${b > a ? 1 : 0} ${u} ${v}`; };
const band = (r, R, a, b) => arc(R, a, b) + arc(r, b, a, 'L') + 'Z';
const flip = (points, x = 1, y = 1) => points.map(([u, v]) => [u * x, v * y]);
const rounded = (points, r) => points.map((p, i) => {      // a polygon with soft corners
  const a = points[(i + points.length - 1) % points.length], b = points[(i + 1) % points.length], c = [].concat(r)[i % [].concat(r).length];
  const to = (q) => { const d = Math.hypot(q[0] - p[0], q[1] - p[1]), t = Math.min(0.5, c / d); return [n(p[0] + (q[0] - p[0]) * t), n(p[1] + (q[1] - p[1]) * t)]; };
  return `${i ? 'L' : 'M'}${to(a).join(' ')}Q${p.map(n).join(' ')} ${to(b).join(' ')}`;
}).join('') + 'Z';

// ------------------------------------------------------------------ letters
const LETTERS = {
  A: [6, 'M0 10V3L2 0H4L6 3V10M0 6.5H6'], B: [6, 'M0 0H4.6L6 1.4V3.6L4.7 5L6 6.4V8.6L4.6 10H0ZM0 5H4.7'], C: [6, 'M6 2.8V1.4L4.6 0H1.4L0 1.4V8.6L1.4 10H4.6L6 8.6V7.2'],
  D: [6, 'M0 0H4.4L6 1.6V8.4L4.4 10H0Z'], E: [5.4, 'M5.4 0H0V10H5.4M0 5H4.6'], G: [6, 'M6 2.8V1.4L4.6 0H1.4L0 1.4V8.6L1.4 10H4.6L6 8.6V5.4H3.4'], H: [6, 'M0 0V10M6 0V10M0 5H6'],
  I: [0, 'M0 0V10'], K: [6, 'M0 0V10M6 0L0.3 5.7M2 4L6 10'], L: [5.2, 'M0 0V10H5.2'], M: [7, 'M0 10V0L3.5 5.6L7 0V10'], N: [6, 'M0 10V0L6 10V0'],
  O: [6, 'M1.4 0H4.6L6 1.4V8.6L4.6 10H1.4L0 8.6V1.4Z'], P: [6, 'M0 10V0H4.6L6 1.4V4.3L4.6 5.7H0'], R: [6, 'M0 10V0H4.6L6 1.4V4.1L4.6 5.5H0M3 5.5L6 10'],
  S: [6, 'M6 2.5V1.4L4.6 0H1.4L0 1.4V3.6L1.4 4.9H4.6L6 6.3V8.6L4.6 10H1.4L0 8.6V7.5'], T: [6, 'M0 0H6M3 0V10'], U: [6, 'M0 0V8.6L1.4 10H4.6L6 8.6V0'], W: [8.6, 'M0 0L2 10L4.3 2.8L6.6 10L8.6 0'],
};
const word = (text, x, y, turn, size, color, more = '') => {
  const gap = 3.1, k = size / 10; let at = 0; const parts = [];
  for (const ch of text) { const [w, d] = LETTERS[ch]; parts.push(`<path transform="translate(${n(at)} 0)" d="${d}"/>`); at += w + gap; }
  return `<g transform="translate(${x} ${y}) rotate(${turn}) scale(${n(k)}) translate(${n(-(at - gap) / 2)} -5)" fill="none" stroke="${color}" stroke-width="2.15" stroke-linejoin="round" ${more}>${parts.join('')}</g>`;
};
/** cut into the case: dark, with the light on its lower right edge. */
const cut = (text, x, y, turn, size) => word(text, x + 0.5, y + 0.6, turn, size, '#8b8986', 'opacity=".34"') + word(text, x, y, turn, size, '#0b0b0c');

// ------------------------------------------------------------------ shape of the inner bezel: it steps outward at four sides
const near = (a, to) => Math.abs(((a - to + 540) % 360) - 180);
const step = (d, inside, outside) => d <= inside ? 1 : d >= outside ? 0 : (outside - d) / (outside - inside);
const reach = (a, base, side, end) => {
  const s = Math.max(step(near(a, 90), 18.6, 21.6), step(near(a, 270), 18.6, 21.6)), t = Math.max(step(near(a, 0), 15.6, 21.4), step(near(a, 180), 15.6, 21.4));
  return base + (side - base) * s + (end - base) * t;
};
const outline = (base, side, end, back = false) => {
  const points = []; for (let a = 0; a < 360; a += 0.6) points.push(P(reach(a, base, side, end), a));
  return poly(back ? points.reverse() : points);
};
const INNER = [129, 135, 142], OUTER = [141, 149, 156];

// ------------------------------------------------------------------ parts
const all = (draw) => [[-1, -1], [1, -1], [-1, 1], [1, 1]].map(([x, y]) => draw(x, y)).join('');
const lug = (x, y) => {
  const shape = rounded(flip([[84, 148], [84, 194], [87, 194], [113, 185.5], [118, 180], [126, 124], [138, 104], [118, 90]], x, y), [0, 1, 2, 2.4, 2.4, 3, 0, 0]);
  return `<path d="${shape}" fill="url(#lug${y < 0 ? 'Top' : 'Low'})"/><path d="${poly(flip([[87, 193.4], [112, 185.4], [116.6, 181.4], [117.5, 179.6], [125.4, 124]], x, y), false)}" fill="none" stroke="#fff" stroke-opacity="${x < 0 ? 0.2 : y < 0 ? 0.13 : 0.06}" stroke-width="1" stroke-linejoin="round"/>`;
};
const plate = (x, y) => {
  const shape = rounded(flip([[114, 148], [109, 152.6], [88.6, 162.4], [86, 160], [86, 148], [78.6, 145], [81.4, 128.4], [109, 110], [114, 108.6], [125.6, 116.4], [118, 137]], x, y), [2, 2, 2, 1, 1, 2, 2, 2, 2, 2, 3]);
  const cx = 101.6 * x, cy = 136.6 * y, star = []; for (let i = 0; i < 12; i++) star.push([cx + (i % 2 ? 5.4 : 7.8) * Math.cos(i * Math.PI / 6 + 0.26), cy + (i % 2 ? 5.4 : 7.8) * Math.sin(i * Math.PI / 6 + 0.26)]);
  return `<path d="${shape}" fill="url(#plate)"/><path d="${shape}" fill="none" stroke="url(#lip)" stroke-width="1.1"/>`
    + `<circle cx="${cx}" cy="${cy}" r="13" fill="#0e0e0f"/><circle cx="${cx}" cy="${cy}" r="11.6" fill="url(#screw)"/><circle cx="${cx}" cy="${cy}" r="11.4" fill="none" stroke="url(#screwLip)" stroke-width="1.3"/>`
    + `<path d="${rounded(star, 2.1)}" fill="#101011"/><path d="${rounded(star.map(([u, v]) => [cx + (u - cx) * 0.8, cy + (v - cy) * 0.8]), 1.7)}" fill="#1d1d1f"/>`;
};
const strap = (y) => {
  const half = [[84, 146], [84, 194], [72.6, 221], [66, 225.6], [49.4, 229.6], [44, 232.4], [27, 234.4]], face = [[43, 146], [43, 198], [40, 214], [44, 232.4], [27, 234.4]];
  const whole = (h) => rounded(flip([...h.map(([u, v]) => [-u, v]), ...h.slice().reverse()], 1, y), 1.4);
  const line = (points, light) => `<path d="${poly(flip(points, 1, y), false)}" fill="none" stroke="#fff" stroke-opacity="${light}" stroke-width="1" stroke-linejoin="round"/>`;
  const slots = [215.6, 224.6].map((v) => `<rect x="-24" y="${y < 0 ? -v - 3.2 : v}" width="48" height="3.2" rx="1.6" fill="#0a0a0b"/><rect x="-23" y="${(y < 0 ? -v - 3.2 : v) + 3.1}" width="46" height=".8" rx=".4" fill="#fff" opacity=".13"/>`).join('');
  return `<path d="${whole(half)}" fill="url(#strap)"/><path d="${whole(face)}" fill="url(#strapFace)"/><path d="${whole(half)}" fill="url(#strapEnd${y < 0 ? 'Top' : 'Low'})"/>`
    + line([[-43, 150], [-43, 198], [-40, 214], [-44, 231]], 0.16) + line([[43, 150], [43, 198], [40, 214], [44, 231]], 0.07) + line([[-83.4, 150], [-83.4, 194], [-72.2, 220.6]], 0.16) + line([[83.4, 150], [83.4, 194], [72.2, 220.6]], 0.07) + slots;
};
const button = (a, b, out, light) => `<path d="${band(160, out - 5, a - 2.2, b + 2.2)}" fill="#161617"/><path d="${band(160, out, a, b)}" fill="url(#${light})" stroke="url(#${light})" stroke-width="2.6" stroke-linejoin="round"/><path d="${band(160, out - 5.4, a, b)}" fill="#2a2a2b"/><path d="${arc(out + 0.2, a + 0.6, b - 0.6)}" fill="none" stroke="#fff" stroke-opacity=".32" stroke-width="1"/>`;
const housing = (y) => {      // the two long buttons on the right, in their guard
  const guard = rounded(flip([[128, 113], [151, 105], [156, 97], [170, 73], [181, 31], [182, 28], [181, 14.4], [171, 12.4], [150, 40]], 1, y), [1, 2, 2, 3, 2, 2, 1.6, 1, 1]);
  const lip = rounded(flip([[156.4, 97], [164.8, 90], [175, 68], [183.4, 32.6], [181, 28.6], [170.4, 73]], 1, y), [1, 3, 4, 2.4, 1, 1]);
  return `<path d="${guard}" fill="url(#guard)"/><path d="${poly(flip([[151, 104.6], [156, 96.6], [170, 72.6], [180.6, 31], [180.6, 15]], 1, y), false)}" fill="none" stroke="#fff" stroke-opacity=".1" stroke-width=".9"/><path d="${lip}" fill="url(#right)"/><path d="${poly(flip([[165.6, 88], [175.2, 67], [183, 33]], 1, y), false)}" fill="none" stroke="#fff" stroke-opacity="${y < 0 ? 0.42 : 0.24}" stroke-width=".9" stroke-linejoin="round"/>`;
};
const strip = (y) => {
  const shape = [];
  for (let a = -13.6; a <= 13.61; a += 1.7) shape.push(P(154.4, a));
  for (let a = 15.6; a >= -15.61; a -= 1.3) shape.push(P(144.2, a));
  const d = poly(flip(shape, 1, y));
  const side = (s) => `<path d="${poly(flip([P(144.6, 15.1 * s), P(153.8, 13.3 * s)], 1, y), false)}" stroke="#ff7a45" stroke-width="1.3" stroke-opacity="${y > 0 ? 0.95 : 0.6}"/>`;
  return `<path d="${d}" fill="#0a0a0a" stroke="#0a0a0a" stroke-width="3" stroke-linejoin="round"/><path d="${d}" fill="url(#flame${y > 0 ? 'Top' : 'Low'})"/>${y > 0 ? `<path d="${d}" fill="url(#shine)"/>` : ''}${side(-1)}${side(1)}`
    + `<path d="${arc(y > 0 ? 153.7 : 153.8, -13.3, 13.3)}" ${y < 0 ? 'transform="scale(1 -1)"' : ''} fill="none" stroke="${y > 0 ? '#ff8248' : '#ff9f72'}" stroke-opacity=".9" stroke-width="1.2"/>`;
};
const ticks = (color, turn, far, wide, short) => {      // the printed line at a side of the glass, open in the middle
  const one = (s) => { const points = []; for (let i = 0; i <= 8; i++) points.push(P(far, s * (wide - (wide - 1.5) * i / 8))); points.push([points[8][0], -(far - short)]); return `<path d="${poly(points, false)}"/>`; };
  return `<g transform="rotate(${turn})" fill="none" stroke="${color}" stroke-width="2.7" stroke-linejoin="miter">${one(-1)}${one(1)}</g>`;
};
const groove = (x, y) => `<path d="${poly(flip([[141.5, 45.5], [164.8, 41], [166.4, 33.6], [147, 36.6]], x, y))}" fill="#19191a"/><path d="${poly(flip([[141.5, 45.5], [164.8, 41]], x, y), false)}" fill="none" stroke="#fff" stroke-opacity="${y < 0 ? 0.05 : 0.16}" stroke-width=".9"/><path d="${poly(flip([[147, 36.6], [166.4, 33.6]], x, y), false)}" fill="none" stroke="#fff" stroke-opacity="${y < 0 ? 0.16 : 0.05}" stroke-width=".9"/>`;

const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-190 -238 380 476" width="380" height="476">
<defs>
<linearGradient id="strap" x1="-84" x2="84" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#2a2a2c"/><stop offset=".12" stop-color="#323234"/><stop offset=".26" stop-color="#1d1d1e"/><stop offset=".74" stop-color="#1b1b1c"/><stop offset=".9" stop-color="#29292b"/><stop offset="1" stop-color="#1a1a1b"/></linearGradient>
<linearGradient id="strapFace" x1="-43" x2="43" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#363638"/><stop offset=".3" stop-color="#2d2d2f"/><stop offset="1" stop-color="#232325"/></linearGradient>
<linearGradient id="lugTop" x1="0" x2="0" y1="-194" y2="-90" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#343436"/><stop offset=".6" stop-color="#29292b"/><stop offset="1" stop-color="#222224"/></linearGradient>
<linearGradient id="lugLow" x1="0" x2="0" y1="90" y2="194" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#272729"/><stop offset="1" stop-color="#19191b"/></linearGradient>
<linearGradient id="plate" x1="-1" x2="1" y1="-1" y2="1" gradientTransform="scale(130)" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#575653"/><stop offset=".5" stop-color="#4a4947"/><stop offset="1" stop-color="#403f3d"/></linearGradient>
<linearGradient id="lip" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".34"/><stop offset=".5" stop-color="#fff" stop-opacity=".08"/><stop offset="1" stop-color="#000" stop-opacity=".45"/></linearGradient>
<radialGradient id="screw" cx=".36" cy=".3" r=".9"><stop offset="0" stop-color="#4b4b4d"/><stop offset=".55" stop-color="#2b2b2d"/><stop offset="1" stop-color="#19191a"/></radialGradient>
<linearGradient id="screwLip" x1="0" x2="1" y1="0" y2="1"><stop offset="0" stop-color="#a5a5a7" stop-opacity=".9"/><stop offset=".45" stop-color="#5a5a5c" stop-opacity=".3"/><stop offset="1" stop-color="#000" stop-opacity=".2"/></linearGradient>
<linearGradient id="ring" x1="-.5" x2=".62" y1="-1" y2="1" gradientTransform="scale(171)" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#454546"/><stop offset=".28" stop-color="#4a4a4b"/><stop offset=".6" stop-color="#3c3c3d"/><stop offset="1" stop-color="#2b2b2c"/></linearGradient>
<linearGradient id="ringShade" x1="0" x2="0" y1="-171" y2="171" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#000" stop-opacity=".62"/><stop offset=".2" stop-color="#000" stop-opacity=".3"/><stop offset=".36" stop-color="#000" stop-opacity="0"/><stop offset=".68" stop-color="#000" stop-opacity="0"/><stop offset=".86" stop-color="#000" stop-opacity=".3"/><stop offset="1" stop-color="#000" stop-opacity=".55"/></linearGradient>
<linearGradient id="bezel" x1="-.7" x2=".7" y1="-1" y2="1" gradientTransform="scale(150)" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#716e6a"/><stop offset=".22" stop-color="#5d5a57"/><stop offset=".5" stop-color="#53514e"/><stop offset=".78" stop-color="#4b4946"/><stop offset="1" stop-color="#5b5956"/></linearGradient>
<linearGradient id="bezelLip" x1="-.7" x2=".7" y1="-1" y2="1" gradientTransform="scale(150)" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#b9b5b0"/><stop offset=".45" stop-color="#7d7a76"/><stop offset="1" stop-color="#8d8a86"/></linearGradient>
<linearGradient id="flameTop" x1="0" x2="0" y1="-155.5" y2="-140" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#ff7a3f"/><stop offset=".3" stop-color="#f4551c"/><stop offset=".7" stop-color="#cf3b08"/><stop offset="1" stop-color="#9c2902"/></linearGradient>
<linearGradient id="flameLow" x1="0" x2="0" y1="139" y2="155" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#c93607"/><stop offset=".5" stop-color="#ee4d14"/><stop offset="1" stop-color="#ff8450"/></linearGradient>
<linearGradient id="shine" x1="-39" x2="39" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#ff9a66" stop-opacity=".5"/><stop offset=".08" stop-color="#4a1000" stop-opacity=".1"/><stop offset=".24" stop-color="#3a0c00" stop-opacity=".62"/><stop offset=".38" stop-color="#ff9a66" stop-opacity=".12"/><stop offset=".5" stop-color="#ffc4a4" stop-opacity=".4"/><stop offset=".62" stop-color="#ff9a66" stop-opacity=".1"/><stop offset=".78" stop-color="#3a0c00" stop-opacity=".5"/><stop offset=".92" stop-color="#4a1000" stop-opacity=".1"/><stop offset="1" stop-color="#ff9a66" stop-opacity=".5"/></linearGradient>
<linearGradient id="guard" x1="130" x2="182" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#19191a"/><stop offset=".7" stop-color="#29292a"/><stop offset="1" stop-color="#1c1c1d"/></linearGradient>
<linearGradient id="strapEndTop" x1="0" x2="0" y1="-236" y2="-190" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#000" stop-opacity=".5"/><stop offset="1" stop-color="#000" stop-opacity="0"/></linearGradient>
<linearGradient id="strapEndLow" x1="0" x2="0" y1="150" y2="236" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#000" stop-opacity=".45"/><stop offset=".3" stop-color="#000" stop-opacity="0"/><stop offset=".6" stop-color="#000" stop-opacity=".05"/><stop offset="1" stop-color="#000" stop-opacity=".55"/></linearGradient>
<linearGradient id="left" x1="-184" x2="-168" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#8d8a86"/><stop offset="1" stop-color="#5f5d5a"/></linearGradient>
<linearGradient id="right" x1="164" x2="184" y1="0" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#454442"/><stop offset="1" stop-color="#85827e"/></linearGradient>
<radialGradient id="glass" cx="-34" cy="-46" r="176" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#14181b"/><stop offset=".6" stop-color="#0d1012"/><stop offset="1" stop-color="#090b0c"/></radialGradient>
<radialGradient id="gleam" cx="-78" cy="-92" r="86" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#dfe6f2" stop-opacity=".13"/><stop offset="1" stop-color="#dfe6f2" stop-opacity="0"/></radialGradient>
<linearGradient id="flameRing" x1="0" x2="1" y1="0" y2="1"><stop offset="0" stop-color="#d9450f"/><stop offset="1" stop-color="#a82e06"/></linearGradient>
</defs>
${strap(-1)}${strap(1)}
<path d="${rounded([[-46, -196], [-40, -201], [40, -201], [46, -196], [43, -160], [-43, -160]], [3, 3, 3, 3, 2, 2])}" fill="#0f0f10"/><path d="${rounded([[-43, -193], [-38, -198.4], [38, -198.4], [43, -193], [40.5, -165], [-40.5, -165]], [3, 3, 3, 3, 2, 2])}" fill="url(#plate)" opacity=".82"/>${word('TORCH', 0.4, -181.7, 0, 10, '#8b8986', 'opacity=".3"')}${word('TORCH', 0, -182.2, 0, 10, '#2a2928')}
${button(288.4, 311, 181.4, 'left')}${button(261, 279.6, 181, 'left')}${button(229, 251.6, 181.4, 'left')}${housing(-1)}${housing(1)}
<path d="${band(160, 178, 281.4, 286.6)}${band(160, 178, 253.4, 258.6)}${band(160, 176, 83, 97)}" fill="#1b1b1c"/>
${all(lug)}
<circle r="171.4" fill="url(#ring)"/><circle r="171.4" fill="url(#ringShade)"/>
<circle r="170.9" fill="none" stroke="#fff" stroke-opacity=".13" stroke-width="1"/>
${all(groove)}
<rect x="157.6" y="-7.4" width="6" height="14.8" rx=".8" fill="#070707"/><rect x="163.4" y="-7.4" width=".9" height="14.8" fill="#fff" opacity=".16"/>
<path d="${band(156, 172.4, -14.4, 14.4)}" fill="#1a1a1b"/><path d="${band(156, 172.4, 165.6, 194.4)}" fill="#161617"/>
${all((x, y) => `<path d="${poly(flip([P(156, 14.2), P(172, 13), P(172, 16.2), P(155.6, 17.6)].map(([u, v]) => [u, -v]), x, y))}" fill="#6b6966" opacity="${y < 0 ? 0.55 : 0.4}"/>`)}
${all(plate)}
<path d="${outline(...OUTER.map((v) => v + 2))}" fill="#0c0c0d"/>
<path d="${outline(...OUTER)}" fill="url(#bezel)"/>
<path d="${outline(...OUTER.map((v) => v - 1.4))}" fill="none" stroke="url(#bezelLip)" stroke-width="1.5" stroke-opacity=".62"/>
<path d="${outline(...INNER.map((v) => v + 1.2))}" fill="none" stroke="#1c1b1a" stroke-width="2.4" stroke-opacity=".6"/>
<path d="${outline(...INNER)}" fill="#020202"/>
${strip(1)}${strip(-1)}
<circle r="125.4" fill="url(#glass)"/><circle r="125.4" fill="none" stroke="#fff" stroke-opacity=".06" stroke-width=".8"/><circle r="125" fill="url(#gleam)"/>
${ticks('#d43c08', 0, 137, 16.6, 8.6)}${ticks('#d43c08', 180, 137, 16.6, 8.6)}${ticks('#6f6d6a', 90, 131.4, 16.6, 6.4)}${ticks('#6f6d6a', 270, 131.4, 16.6, 6.4)}
${word('LIGHT', -99.6, -56.4, -58, 9.6, '#85847f')}${word('UP', -113.6, 0, 90, 9.6, '#85847f')}${word('DOWN', -99.6, 58.4, 58, 9.6, '#85847f')}${word('BACK', 99.6, 58.4, -58, 9.6, '#85847f')}
<rect x="-27.4" y="99.4" width="54.8" height="17.4" rx="3.4" fill="#85847f"/>${word('SOLAR', 0, 108.1, 0, 9.4, '#0b0d0e')}
${cut('CTRL', -138, -77.4, -60.7, 10.4)}${cut('MENU', -161.4, 0, 90, 10.4)}${cut('ABC', -138, 77.4, 60.7, 10.4)}${cut('GPS', 138, -77.4, 60.7, 10.4)}${cut('SET', 138, 77.4, -60.7, 10.4)}
<path d="M56 -98.6A41.6 41.6 0 1 0 56 -15.4A41.6 41.6 0 1 0 56 -98.6Z" fill="#0b0d0f"/>
<circle cx="56" cy="-57" r="36.4" fill="none" stroke="url(#flameRing)" stroke-width="3.4"/><path d="M54.7 -97V-90.4H57.3V-97Z" fill="#0b0d0f"/>
</svg>
`;
writeFileSync(`${HERE}watch.svg`, svg);
const b = await start();
await b.size(380, 476, 3);
await b.open('shot=1');
await b.send('Emulation.setDefaultBackgroundColorOverride', { color: { r: 0, g: 0, b: 0, a: 0 } });
await b.js(`(async () => { document.body.innerHTML = '<img style="display:block" src="data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}">'; document.body.style.cssText = document.documentElement.style.cssText = 'margin:0;background:none'; await document.images[0].decode(); return 1; })()`);
await sleep(150);
writeFileSync(`${HERE}../../Resources/Assets.xcassets/WatchFront.imageset/watch.png`, await b.picture());
await b.stop();
process.exit(0);
