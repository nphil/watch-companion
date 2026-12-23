// Presses every control on every page the way a finger does, and lists what each one did.
// node press.mjs [part of an address]   A control fails when nothing changes, when something covers it,
// when a row with an arrow opens nothing, or when Back or Close does not bring back the page as it was.
import { start, sleep } from './browser.mjs';
import { PAGES, STATES } from './pages.mjs';

const only = process.argv[2]; const b = await start(); await b.size(402, 874, 1, true); let fails = 0; let count = 0;
await b.send('Page.addScriptToEvaluateOnNewDocument', { source: `(${() => {
  const shown = (e) => e.checkVisibility({ visibilityProperty: true, opacityProperty: true }); const name = (e) => (e.getAttribute('aria-label') || e.textContent || e.placeholder || '').replace(/\s+/g, ' ').trim();
  const W = window.probe = { top: () => [...document.querySelectorAll('.stack.in>.page:last-of-type,.sheet,.cover')].at(-1),
    list() { const top = W.top(); const all = [...top.querySelectorAll('button,input,[role=slider],[role=spinbutton],[role=radio]')]; if (!top.matches('.sheet,.cover')) all.push(...document.querySelectorAll('.tabbar button')); W.all = all.filter((e) => shown(e) && !e.disabled && !e.closest('[inert]') && getComputedStyle(e).pointerEvents !== 'none' | !!e.closest('.tabbar')); return W.all.map((e) => ({ name: name(e).slice(0, 60), slider: e.matches('[role=slider],[role=spinbutton]'), tab: !!e.closest('.tabbar'), arrow: !!e.querySelector(':scope>.ch,:scope>.ph2>.ic'), chosen: ['aria-selected', 'aria-pressed', 'aria-current', 'aria-checked'].some((k) => /true|page/.test(e.getAttribute(k) ?? '')), sw: e.matches('[role=switch],[role=checkbox]'), wheel: e.matches('.wc') })); },
    at(i) { const e = W.all[i]; if (e.closest('.scroll,.sheet-b,.rest-b.open')) e.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' }); const r = e.getBoundingClientRect(); const ring = e.matches('.ring,.hit'); const x = ring ? r.x + 24 : r.x + r.width / 2; const y = r.y + r.height / 2; const hit = document.elementFromPoint(x, y); return { x, y, w: r.width, h: r.height, off: y > innerHeight || y < 0, ok: !!hit && (e.contains(hit) || !!e.closest('.tabbar') && !!hit.closest('.tabbar')), rest: !!e.closest('.rest-b:not(.open)') }; },
    look() { const top = W.top(); const kind = top.matches('.sheet') ? 'sheet' : top.matches('.cover') ? 'screen' : 'page'; const title = top.getAttribute('aria-label') || name(top.querySelector('b') ?? top); const words = []; const w = document.createTreeWalker(top, 4); while (w.nextNode()) if (shown(w.currentNode.parentElement)) words.push(w.currentNode.data.trim()); const set = [...top.querySelectorAll('[aria-selected],[aria-pressed],[aria-checked],[aria-valuenow],[aria-valuetext],[aria-disabled]')].map((e) => ['aria-selected', 'aria-pressed', 'aria-checked', 'aria-valuenow', 'aria-valuetext', 'aria-disabled'].map((k) => e.getAttribute(k) ?? '').join('/'));
      return { layer: `${kind} "${title}"`, tab: document.querySelector('.tabbar [aria-current],.tabbar .on')?.textContent ?? '', depth: document.querySelectorAll('.stack.in>.page').length, layers: document.querySelectorAll('.sheet,.cover').length, words, set, toast: [...document.querySelectorAll('.toast')].map(name).join(), field: document.activeElement?.matches('input') ? 'the keyboard' : '', values: [...top.querySelectorAll('input')].map((i) => i.value).join(), scroll: Math.round(top.querySelector('.scroll,.sheet-b')?.scrollTop ?? 0), rest: document.querySelector('.stack.in .rest')?.style.transform ?? '' }; },
    arrows: () => [...W.top().querySelectorAll('.ch')].filter((e) => shown(e) && !e.closest('button')).length };
}})()` });
const run = async (s) => JSON.parse(await b.js(`JSON.stringify(probe.${s})`) ?? 'null'); const touch = (type, x, y) => b.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] });
const settle = async () => { let was = ''; for (let i = 0; i < 30; i++) { const r = await b.js(`(()=>{const r=probe.top().getBoundingClientRect();return [r.x,r.y,document.querySelectorAll('.sheet,.cover,.page').length].join()})()`); if (r === was) return; was = r; await sleep(70); } };
const same = (a, c) => a.layer === c.layer && a.tab === c.tab && a.depth === c.depth && a.layers === c.layers && a.words.join() === c.words.join() && a.set.join() === c.set.join() && a.values === c.values;
const diff = (a, c) => { // what a person sees change
  if (c.toast && c.toast !== a.toast) return `says "${c.toast}"${a.layer !== c.layer ? `, back on ${c.layer}` : ''}`; if (c.layers > a.layers || c.depth > a.depth && c.layers === a.layers) return `opens ${c.layer}`; if (c.layers < a.layers || c.depth < a.depth) return `closes, shows ${c.layer}`; if (a.tab !== c.tab) return `goes to ${c.tab}`; if (a.layer !== c.layer) return `shows ${c.layer}`;
  const new_ = c.words.filter((w) => w && !a.words.includes(w)); const gone = a.words.filter((w) => w && !c.words.includes(w)); if (new_.length || gone.length) return `${gone.slice(0, 3).join(' ') || 'nothing'} -> ${new_.slice(0, 3).join(' ') || 'gone'}`; if (a.set.join() !== c.set.join()) { const i = c.set.findIndex((s, k) => s !== a.set[k]); return `${(a.set[i] ?? '').replace(/^\/+|\/+$/g, '')} -> ${(c.set[i] ?? '').replace(/^\/+|\/+$/g, '')}`; }
  if (a.words.join() !== c.words.join()) return 'the order changes'; if (a.values !== c.values) return `field: ${c.values}`; if (c.field && !a.field) return `opens ${c.field}`; if (a.rest !== c.rest) return 'the sheet moves'; if (Math.abs(a.scroll - c.scroll) > 4) return 'the page scrolls'; return '';
};
const seen = new Set(); const queue = [...PAGES, ...STATES].filter((a) => !only || a.includes(only)).map((at) => ({ at, way: [] }));
const open = async ({ at, way }) => { await b.open(`t=dark&shot=1&${/hold/.test(at) ? '' : 'hold=1&'}${at}`); await sleep(/pair\.3/.test(at) ? 900 : 260); await settle(); for (const n of way) { const l = await run('list()'); const i = l.findIndex((c) => c.name === n); const p = await run(`at(${i})`); await touch('touchStart', p.x, p.y); await sleep(30); await touch('touchEnd'); await sleep(420); await settle(); } };
while (queue.length) {
  const job = queue.shift(); await open(job); const first = await run('look()'); const state = job.at.match(/state=\w+/)?.[0] ?? ''; const key = `${state} ${first.layer}`; if (job.way.length && seen.has(key)) continue; seen.add(key); const home = `${job.at || 'today'}${job.way.map((w) => ` > ${w}`).join('')}`; console.log(`\n${home}   ${first.layer}`);
  const loose = await run('arrows()'); if (loose) { fails++; console.log(`  FAIL ${loose} arrows on rows that open nothing`); }
  let list = await run('list()'); const n = list.length; const tabs = !/p=/.test(job.at) || /^p=(acts|apps|watch)$/.test(job.at);
  for (let i = 0; i < n; i++) {
    const c = list[i]; if (!c || c.tab && !tabs) continue; const p = await run(`at(${i})`); if (p.rest && (p.off || !p.ok)) continue; count++;
    if (!p.ok) { fails++; console.log(`  FAIL ${c.name || '?'}: something covers it`); continue; }
    await sleep(60); const was = await run('look()'); if (was.toast) { await sleep(2600); was.toast = ''; } let held; await touch('touchStart', p.x, p.y); await sleep(40);
    if (c.slider) { for (let k = 1; k <= 8; k++) { await touch('touchMove', p.x + (c.wheel ? 0 : 7 * k), p.y - (c.wheel ? 9 : 4) * k); await sleep(20); } await sleep(120); held = await run('look()'); }
    await touch('touchEnd'); await sleep(c.slider ? 700 : 420); await settle(); let now = await run('look()'); let what = held ? diff(was, held) || diff(was, now) : diff(was, now); let good = !!what;
    if (!what && c.chosen && !c.sw) { what = 'already chosen'; good = true; } if (c.arrow && !/^(opens|goes)/.test(what)) { good = false; what = `${what || 'nothing'}, although it has an arrow`; }
    let note = ''; const opened = now.layers > was.layers || now.depth > was.depth && now.layers === was.layers;
    if (opened) { // and back again
      if (!state && !seen.has(` ${now.layer}`)) queue.push({ at: job.at, way: [...job.way, c.name] });
      const l = await run('list()'); const k = l.findIndex((x) => /^(Back|Close|Cancel)$/.test(x.name)); if (k < 0) { if (now.layer !== 'screen "Connect your watch"') { good = false; note = ', but there is no way back'; } } else { const q = await run(`at(${k})`); await touch('touchStart', q.x, q.y); await sleep(30); await touch('touchEnd'); await sleep(420); await settle(); const end = await run('look()'); if (!same({ ...was }, end)) { good = false; note = `, but Back leaves it different: ${diff(was, end)}`; } }
      now = await run('look()');
    } else if (c.sw) { const q = await run(`at(${i})`); await touch('touchStart', q.x, q.y); await sleep(30); await touch('touchEnd'); await sleep(400); now = await run('look()'); if (now.set.join() !== was.set.join()) { good = false; note = ', but a second press does not undo it'; } }
    if (!good) fails++; console.log(`  ${good ? 'ok  ' : 'FAIL'} ${c.name || '?'}: ${what || 'nothing happens'}${note}`);
    if (!same(was, now)) await open(job); list = await run('list()'); if (list.length !== n) { await open(job); list = await run('list()'); }
  }
}
for (const e of b.errors) { fails++; console.log(`FAIL error: ${e}`); }
console.log(`\n${count} controls pressed, ${fails} with a problem`); await b.stop(); process.exit(fails ? 1 : 0);
