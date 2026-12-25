// The app's colour themes: twenty dark, twenty light. One seed a theme; everything else is worked out from it here, and
// lifted until it can be read. `node design/look/themes.mjs` checks every pair and writes App/Look/Themes.swift.
//   ground, ink: the page and its words        accent: what can be touched        spark: the loud one, for hands and marks
//   heart, energy, stress, sun: the measures   glows: two lights behind the clock  motif: what is drawn there (motifs.js)

// ---- colour, in OKLCH: equal steps look equal
const lin = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const gam = (c) => (c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055);
export const rgb = (hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
export const hex = (c) => `#${c.map((x) => Math.round(Math.max(0, Math.min(1, x)) * 255).toString(16).padStart(2, '0')).join('').toUpperCase()}`;
const toLab = (h) => {
  const [r, g, b] = rgb(h).map(lin);
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
};
const fromLab = ([L, a, b]) => {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3; const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3; const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s];
};
export const lch = (h) => { const [L, a, b] = toLab(h); return [L, Math.hypot(a, b), Math.atan2(b, a) * 180 / Math.PI]; };
export const col = (L, C, H) => { // as strong as the screen can show it
  for (let c = C; ; c -= 0.004) { const v = fromLab([L, c * Math.cos(H * Math.PI / 180), c * Math.sin(H * Math.PI / 180)]); if (c <= 0 || v.every((x) => x > -0.0005 && x < 1.0005)) return hex(v.map((x) => gam(Math.max(0, Math.min(1, x))))); }
};
export const mix = (a, b, k) => { const [p, q] = [toLab(a), toLab(b)]; return hex(fromLab(p.map((x, i) => x + (q[i] - x) * k)).map((x) => gam(Math.max(0, x)))); };
const lum = (h) => { const [r, g, b] = rgb(h).map(lin); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
export const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
/** The colour itself, or the nearest lightness at which it can be read on all of these. */
const legible = (c, on, min) => { const [L, C, H] = lch(c); const up = lum(on[0]) < 0.2 ? 1 : -1; for (let i = 0; i < 120; i++) { const x = i ? col(L + up * i * 0.005, C, H) : c; if (on.every((g) => contrast(x, g) >= min)) return x; } return up > 0 ? '#FFFFFF' : '#000000'; };

// ---- the seeds
//     id           name              ground     ink        accent     spark      heart      energy     stress     sun        glows                     motif
const DARK = [
  ['rosepine',   'Rosé Pine',       '#191724', '#F2EFF6', '#A79BF5', '#F6C177', '#EB6F92', '#9CCFD8', '#F0A98C', '#F6C177', ['#5B4796', '#2A5670'], 'none'],
  ['ember',      'Ember',           '#19100D', '#FFF1E6', '#FF8552', '#FF5A1F', '#FF6B5E', '#FFC857', '#6FC2B8', '#FFD27A', ['#8A2F12', '#4A1A12'], 'embers'],
  ['dive',       'Deep Dive',       '#03171F', '#E4F7F5', '#3FE3C4', '#FFD447', '#FF8271', '#54B9FF', '#FFC15E', '#FFD98A', ['#0B5A68', '#0A2F63'], 'sonar'],
  ['aurora',     'Aurora',          '#0A1322', '#EAF6F3', '#69F0AE', '#B388FF', '#FF85B8', '#6FD3FF', '#C6A6FF', '#F7E08A', ['#1C8F72', '#5A3DB5'], 'aurora'],
  ['neon',       'Neon Alley',      '#130822', '#FAEDFF', '#FF5AD9', '#22E6F2', '#FF5F8F', '#2BE4EE', '#FFD447', '#FFE27A', ['#7D1FA6', '#12518F'], 'grid'],
  ['espresso',   'Espresso',        '#1C130F', '#F8ECDD', '#E0A66A', '#F2C48D', '#EC7B6E', '#A9C78F', '#E6B450', '#F3CB86', ['#5E3A22', '#3C2518'], 'steam'],
  ['blackberry', 'Blackberry',      '#1B0E24', '#F9EBF8', '#E070C0', '#7FE8C4', '#FF7596', '#7FE3C4', '#FFBA70', '#FFD28A', ['#6A2070', '#2C3078'], 'halftone'],
  ['racing',     'Racing Green',    '#0A1D15', '#F5F0DD', '#E4BC5E', '#F4F0DC', '#F28A73', '#7FD0A6', '#D9B4F0', '#F0CC78', ['#1D5C3C', '#42521E'], 'pinstripe'],
  ['oxblood',    'Oxblood',         '#210B11', '#FDEBE5', '#EDBE7A', '#FF6A5E', '#FF7070', '#8FCBC4', '#F5A474', '#F2C980', ['#74152A', '#431A40'], 'rays'],
  ['carbon',     'Carbon Lime',     '#111311', '#F2F6EC', '#C8F53A', '#C8F53A', '#FF6E7E', '#5FE3D3', '#FFB640', '#F5E663', ['#3F5012', '#1C2C2E'], 'weave'],
  ['cosmos',     'Cosmos',          '#0D0E2A', '#EFF1FF', '#95A6FF', '#FFB07A', '#FF8AA8', '#78E2EA', '#FFC48C', '#FFD99A', ['#3E30A8', '#7F2D72'], 'stars'],
  ['petrol',     'Petrol',          '#042327', '#EAF6F0', '#FFA05C', '#FFA05C', '#FF8178', '#6BDCCB', '#F5D367', '#FFD98A', ['#0E6468', '#1D3E2C'], 'contour'],
  ['moss',       'Night Moss',      '#131A0F', '#F1F4E4', '#B0CF72', '#F2A65A', '#EE907A', '#79CBB4', '#EABF62', '#F0CF7A', ['#3E5822', '#4C3818'], 'fern'],
  ['brass',      'Plum and Brass',  '#23142A', '#FAEFEB', '#E6B663', '#E6B663', '#F48199', '#A2CAEC', '#DDA2E6', '#F2CB85', ['#602C66', '#60401F'], 'deco'],
  ['polar',      'Polar Night',     '#161F2E', '#EDF3FA', '#8CCBE0', '#F4B8A0', '#F0909A', '#A8DDAE', '#EFD08F', '#F2D9A0', ['#2F527A', '#423C70'], 'peaks'],
  ['jazz',       'Midnight Jazz',   '#0A0F2F', '#F8F1E0', '#F6C945', '#F6C945', '#FF7885', '#63C8F6', '#CAA0F4', '#FFDB7A', ['#1E3299', '#40195C'], 'grooves'],
  ['cola',       'Cherry Cola',     '#1D0A13', '#FFECF1', '#FF6A86', '#FFE3C2', '#FF5478', '#8FD9C0', '#FFB98C', '#FFD08A', ['#84143C', '#43200E'], 'bubbles'],
  ['miami',      'Miami Night',     '#1A0E33', '#FFF1FA', '#FF9466', '#FF4FA3', '#FF5CA2', '#43DCE8', '#FFD56B', '#FFC46B', ['#83299A', '#C0506B'], 'sunset'],
  ['confetti',   'Night Confetti',  '#1B2130', '#F7F3ED', '#FF9484', '#FFD15C', '#FF7387', '#7AD2CC', '#F5CD7C', '#FFD88C', ['#34547A', '#5E3444'], 'confetti'],
  ['onyx',       'Onyx',            '#000000', '#FFFFFF', '#7DB6FF', '#FF453A', '#FF5470', '#4CD6E8', '#FFB24A', '#FFD54A', ['#0C1A2E', '#1E0C1C'], 'none'],
];
const LIGHT = [
  ['dawn',       'Rosé Dawn',       '#FAF4ED', '#1F1A2A', '#6B5794', '#D07A1C', '#B4506C', '#2F7C93', '#B5603F', '#B06A0C', ['#F6CFD3', '#D3E3E4'], 'none'],
  ['butter',     'Butter',          '#FFF2C2', '#19203F', '#2B4AD0', '#E8432E', '#D0344B', '#17756A', '#B4580A', '#B87400', ['#FFDF80', '#FFD3B8'], 'gingham'],
  ['sorbet',     'Sorbet',          '#FFE8DE', '#3A142E', '#CF2A68', '#FF7A45', '#CE2B52', '#0F7A69', '#B9540F', '#B86A00', ['#FFBBCD', '#FFE09E'], 'scoops'],
  ['porcelain',  'Porcelain',       '#F1F6FC', '#0C1D44', '#1C4BC0', '#1C4BC0', '#C0304A', '#127486', '#A95B16', '#A86A00', ['#BDD6FA', '#E3DDFA'], 'lattice'],
  ['matcha',     'Matcha',          '#E8F0D4', '#1B2A14', '#457526', '#B0333F', '#AE3543', '#1A716D', '#9A5A0C', '#8F6A00', ['#CBE29C', '#F6E4BC'], 'seigaiha'],
  ['terracotta', 'Terracotta',      '#F8E3D2', '#34180E', '#AF421A', '#1A6A70', '#AE2B46', '#1A6A70', '#8A5608', '#9C6200', ['#F4B690', '#E9D0A0'], 'arches'],
  ['bluesky',    'Blue Sky',        '#DAEFFF', '#08213D', '#1261C0', '#F0560E', '#C52B4B', '#0B6E88', '#A85108', '#A86A00', ['#A3D7FF', '#FFF1CC'], 'clouds'],
  ['lilac',      'Lilac',           '#EFE6FF', '#24123E', '#6636CB', '#E0218A', '#BC2664', '#157371', '#A45114', '#99640A', ['#D0B9FF', '#FFCFE9'], 'halftone'],
  ['lemonade',   'Lemonade',        '#FFF8CF', '#26280F', '#46730F', '#F2A900', '#C93434', '#0C746C', '#A65E00', '#9A6C00', ['#FFEC7D', '#D5F0A6'], 'citrus'],
  ['flamingo',   'Flamingo',        '#FFDAE0', '#3B0D20', '#BA1A50', '#0F766E', '#BE1A3A', '#0D6F68', '#A64C15', '#A56000', ['#FFA9BB', '#FFDCAE'], 'ripples'],
  ['mintchip',   'Mint Chip',       '#D8F4E8', '#22160F', '#0C7455', '#5B3423', '#C02F4A', '#17688F', '#985210', '#8E6200', ['#ABEAD0', '#E6F7C0'], 'chips'],
  ['riviera',    'Riviera',         '#E6F5F8', '#08293A', '#CB3A25', '#0A6C80', '#C02845', '#0A6C80', '#A65705', '#A86600', ['#9FE0EB', '#FFE5BC'], 'awning'],
  ['newsprint',  'Newsprint',       '#F2EDE2', '#141210', '#B8241A', '#B8241A', '#AE241C', '#1C5A84', '#7C5800', '#7E5C00', ['#E4DBC6', '#EAD6CB'], 'halftone'],
  ['apricot',    'Apricot',         '#FFE0BA', '#361E0C', '#B0480A', '#D6336C', '#B92A49', '#126D72', '#825C00', '#9A5E00', ['#FFC078', '#FFCACA'], 'sunset'],
  ['dune',       'Dune',            '#F1E2C4', '#2D2312', '#8E520F', '#3A6B4A', '#AC3636', '#38684A', '#7D5400', '#8A5C00', ['#E7C586', '#F4C29C'], 'dunes'],
  ['wine',       'Rosewater',       '#FAE4E6', '#300C18', '#8A1538', '#8A1538', '#B41C42', '#24687F', '#A04F17', '#9C6000', ['#F5B9C3', '#E7D0F3'], 'damask'],
  ['lagoon',     'Lagoon',          '#D6F1F0', '#0B2830', '#08657F', '#FF6B4A', '#BC3350', '#08706A', '#9A570B', '#8E6400', ['#98E0DA', '#C5DBFF'], 'sonar'],
  ['marigold',   'Marigold',        '#FFE59A', '#3A100E', '#981829', '#981829', '#B21936', '#14655A', '#934800', '#8A5A00', ['#FFC93F', '#FFB183'], 'petals'],
  ['fjord',      'Fjord',           '#E3EBF0', '#13222E', '#255D70', '#C4532B', '#B13349', '#276F45', '#965509', '#8A6100', ['#B5CEDD', '#DDE8C4'], 'peaks'],
  ['seventies',  'Seventies',       '#F7E6C4', '#2F1A11', '#B24911', '#17695F', '#AE2D35', '#17695F', '#8A5800', '#96600A', ['#F2B248', '#DC8A56'], 'rainbow'],
];

// The two the app began with keep the colours they were drawn with.
const FIXED = {
  dawn: { ground: '#FAF4ED', panel: '#FFFCF8', raised: '#F3EAE3', well: '#EFE6DF', ink2: '#575068', ink3: '#6A627C', accent: '#6B5794', accentInk: '#FFFFFF', heart: '#B4506C', energy: '#2F7C93', energyFill: '#C3D8DC', stress: '#B5603F', sun: '#B06A0C', bad: '#A8435F', route: '#A8435F', routeEdge: '#FFFCF8', quiet: '#9281B7', steady: '#8163B4', hard: '#C87650', awake: '#C87650', light: '#6975D6', dreaming: '#9C7BD4', deep: '#2F4BB4', line: '#49375A' },
  rosepine: { ground: '#191724', panel: '#23202F', raised: '#2E2A3D', well: '#121019', ink2: '#B9B4C8', ink3: '#9D98B0', accent: '#A79BF5', accentInk: '#17131F', heart: '#EB6F92', energy: '#9CCFD8', energyFill: '#24344A', stress: '#F0A98C', sun: '#F6C177', bad: '#EB6F92', route: '#F6C177', routeEdge: '#191724', quiet: '#776C98', steady: '#C4A7E7', hard: '#F0A98C', awake: '#F5B48C', light: '#7F8CF6', dreaming: '#CDC0FA', deep: '#4C6EF0', line: '#FFFFFF' },
};
const make = (isDark) => ([id, name, ground, ink, accent, spark, heart, energy, stress, sun, glows, motif]) => {
  const lift = isDark ? 0.42 : 0.62; // how strong a glow gets at its brightest
  const lit = glows.map((g) => mix(ground, g, lift)); const on = [ground, ...lit];
  const panel = id === 'dawn' ? '#FFFCF8' : isDark ? mix(ground, ink, id === 'onyx' ? 0.085 : 0.055) : mix(ground, '#FFFFFF', 0.62);
  const raised = isDark ? mix(ground, mix(ink, accent, 0.4), 0.135) : mix(ground, mix(ink, accent, 0.5), 0.06);
  const all = [...on, panel, raised];
  const words = (k, min) => legible(mix(ink, ground, k), all, min);
  const data = (c) => legible(c, [ground, panel, raised, ...lit], 4.5);
  const [a, h, e, s] = [accent, heart, energy, stress].map(data); const hueOf = (c) => lch(c)[2];
  const loud = (c) => legible(c, [ground, panel, raised], 4.6);
  // the night lies between blue and lilac, unless the page itself does: then it leaves
  const near = (x, y) => Math.abs(((x - y + 540) % 360) - 180); const night = [285, 235, 320, 200].find((x) => near(x, hueOf(ground)) > 35 || lch(ground)[1] < 0.03) ?? 285;
  const stage = (L, C, dh = 0) => legible(col(L, C, night + dh), [ground, panel], 3);
  const p = {
    ground, panel, raised, well: isDark ? mix(ground, '#000000', 0.32) : mix(ground, ink, 0.075), ink, ink2: words(0.26, 4.6), ink3: words(0.38, 4.5),
    accent: a, accentInk: ['#FFFFFF', mix('#000000', ground, isDark ? 0.5 : 0.1)].sort((x, y) => contrast(y, a) - contrast(x, a))[0], spark: legible(spark, [ground, ...lit], 3),
    heart: h, energy: e, energyFill: mix(ground, e, isDark ? 0.24 : 0.28), stress: s, sun: legible(sun, [ground, panel, ...lit], 3), bad: h,
    route: isDark ? sun : legible(heart, [panel], 4.5), routeEdge: isDark ? ground : panel,
    quiet: legible(mix(a, ground, 0.42), [ground, panel], 3), steady: legible(mix(a, h, 0.22), [ground, panel], 3), hard: legible(s, [ground, panel], 3),
    awake: legible(s, [ground, panel], 3), light: stage(isDark ? 0.68 : 0.58, 0.15), dreaming: stage(isDark ? 0.86 : 0.66, isDark ? 0.09 : 0.13, 25), deep: stage(isDark ? 0.56 : 0.44, 0.2, -10),
    line: isDark ? '#FFFFFF' : ink, glows, lift, motif, ...FIXED[id],
  };
  for (const k of ['awake', 'light', 'dreaming', 'deep']) p[`${k}Strong`] = loud(p[k]); // for increased contrast
  return { id, name, isDark, ...p };
};
export const themes = [...DARK.map(make(true)), ...LIGHT.map(make(false))];
export const theme = (id) => themes.find((t) => t.id === id);

// ---- the check, and the app's table
if (globalThis.process && process.argv[1] === import.meta.filename) {
  let weak = 0; const say = (t, what, c, min) => { if (c < min) { weak++; console.log(`${t.name}: ${what} ${c.toFixed(2)}, wanted ${min}`); } };
  for (const t of themes) {
    const lit = t.glows.map((g) => mix(t.ground, g, t.lift)); const pages = [t.ground, t.panel, t.raised, ...lit]; const old = t.id in FIXED;
    for (const g of pages) { say(t, 'ink', contrast(t.ink, g), 7); say(t, 'ink2', contrast(t.ink2, g), 4.5); say(t, 'ink3', contrast(t.ink3, g), old ? 3.4 : 4.4); for (const k of ['accent', 'heart', 'energy', 'stress']) say(t, k, contrast(t[k], g), old ? 2.9 : 4.4); }
    say(t, 'words on accent', contrast(t.accentInk, t.accent), 4.5); for (const k of ['spark', 'sun', 'awake', 'light', 'dreaming', 'deep', 'quiet', 'steady', 'hard']) say(t, k, contrast(t[k], t.ground), 2.9);
    // the three measures stand beside each other: they must not look the same
    const far = (a, b) => Math.hypot(...toLab(a).map((x, i) => x - toLab(b)[i])); for (const [a, b] of [['heart', 'energy'], ['heart', 'stress'], ['energy', 'stress']]) say(t, `${a} and ${b} apart`, far(t[a], t[b]) * 100, 7);
  }
  if (weak) { console.log(`${weak} weak`); process.exit(1); }
  const ROLES = ['ground', 'panel', 'raised', 'well', 'ink', 'ink2', 'ink3', 'accent', 'accentInk', 'spark', 'heart', 'energy', 'energyFill', 'stress', 'sun', 'bad', 'route', 'routeEdge', 'quiet', 'steady', 'hard', 'awake', 'light', 'dreaming', 'deep', 'awakeStrong', 'lightStrong', 'dreamingStrong', 'deepStrong', 'line', 'glowA', 'glowB'];
  const rows = themes.map((t) => { const c = { ...t, glowA: t.glows[0], glowB: t.glows[1] }; const hexes = ROLES.map((r) => `0x${c[r].slice(1)}`); const lines = []; for (let i = 0; i < hexes.length; i += 8) lines.push(`            ${hexes.slice(i, i + 8).join(', ')},`); return `        Theme(id: "${t.id}", name: "${t.name}", isDark: ${t.isDark}, motif: .${t.motif}, lift: ${t.lift}, colors: [\n${lines.join('\n')}\n        ]),`; });
  const { writeFileSync } = await import('node:fs');
  writeFileSync(new URL('../../App/Look/Themes.swift', import.meta.url), `// Written by design/look/themes.mjs. Do not change it here.\nimport SwiftUI\n\nextension Theme {\n    /// In the order of \`colors\`.\n    enum Role: Int, CaseIterable {\n        case ${ROLES.slice(0, 9).join(', ')}\n        case ${ROLES.slice(9, 18).join(', ')}\n        case ${ROLES.slice(18, 25).join(', ')}\n        case ${ROLES.slice(25).join(', ')}\n    }\n\n    static let all: [Theme] = [\n${rows.join('\n')}\n    ]\n}\n`);
  console.log(`${themes.length} themes, all legible, written`);
}
