// Pictures of the mock-up: node shots.mjs <folder> [set] [width height scale]
// The set is a comma list of theme:address (dark:p=hike&y=500), "all", or "ship" for the pictures that go with DESIGN.md.
import { mkdir, writeFile } from 'node:fs/promises';
import { PLACES, PAGES, STATES } from './pages.mjs';
import { start, sleep } from './browser.mjs';

const [out, set = 'ship', w = 402, h = 874, s = 2] = process.argv.slice(2); await mkdir(out, { recursive: true }); const both = (l) => ['dark', 'light'].flatMap((t) => l.map((p) => `${t}:${p}`));
const list = set === 'all' ? both([...PAGES, ...STATES]) : set === 'ship' ? [...both([...PLACES, 'p=hike']), ...STATES.map((p) => `dark:${p}`)] : set.split(',');
const b = await start(); await b.size(+w, +h, +s, true); let bad = 0;
for (const x of list) { const i = x.indexOf(':'); const t = x.slice(0, i); const p = x.slice(i + 1); await b.open(`shot=1&t=${t}&${p}`); await sleep(/pair\.3/.test(p) ? 4700 : 650); await writeFile(`${out}/${t}-${(p || 'today').replace(/state=|p=|&hold=1/g, '').replace(/[^\w.]+/g, '_')}.png`, await b.picture()); if (b.errors.length > bad) { console.log(x, b.errors.slice(bad).join('\n').slice(0, 500)); bad = b.errors.length; } }
await b.stop(); console.log(`${list.length} pictures, ${bad} errors`); process.exit(0);
