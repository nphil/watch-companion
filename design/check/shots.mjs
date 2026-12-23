// Pictures of the mock-up: node shots.mjs <folder> <set> [width height scale]
// A set is a comma list of d:theme:page[&more], or "all" for every screen in both themes.
import { mkdir, writeFile } from 'node:fs/promises';
import { start, sleep } from './browser.mjs';

const PAGES = { 1: ['', '&at=430', 'y=560', 'p=sleep', 'p=sleep&y=420', 'p=acts', 'p=training', 'p=hike', 'p=hike.190', 'p=hike&y=500', 'p=run', 'p=apps', 'p=apps&y=400', 'p=app', 'p=app.40', 'p=app&y=520', 'p=source', 'p=watch', 'p=watch&y=360', 'p=alarms', 'p=alarms.0', 'p=face', 'p=connections', 'p=pair.1', 'p=pair.2', 'p=pair.3'], 2: ['', '&at=430', 'p=acts', 'p=hike', 'p=hike.190', 'p=apps', 'p=watch', 'p=watch&y=400'], 3: ['', '&at=430', '&at=1500', 'p=hike', 'p=hike.190', 'p=apps', 'p=watch', 'p=watch&y=400'] };
const [out, set = 'all', w = 402, h = 874, s = 2] = process.argv.slice(2); await mkdir(out, { recursive: true });
const list = set === 'all' ? [1, 2, 3].flatMap((d) => ['dark', 'light'].flatMap((t) => PAGES[d].map((p) => `${d}:${t}:${p}`))) : /^all\d$/.test(set) ? ['dark', 'light'].flatMap((t) => PAGES[set[3]].map((p) => `${set[3]}:${t}:${p}`)) : set.split(',');
const b = await start(); await b.size(+w, +h, +s, true); let bad = 0;
for (const x of list) { const [d, t, p = ''] = x.split(':'); await b.open(`shot=1&d=${d}&t=${t}&${p.includes('=') || !p ? p : `p=${p}`}`); await sleep(p.startsWith('p=pair.3') ? 2200 : 650); await writeFile(`${out}/${d}-${t}-${(p || 'home').replace(/^p=/, '').replace(/[^\w.]+/g, '_')}.png`, await b.picture()); if (b.errors.length > bad) { console.log(x, b.errors.slice(bad).join('\n').slice(0, 500)); bad = b.errors.length; } }
await b.stop(); console.log(`${list.length} pictures, ${bad} errors`); process.exit(0);
