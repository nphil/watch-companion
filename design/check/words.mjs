// Every word on every page, one text after another, and the texts that are too long. node words.mjs [--long]
import { start, sleep } from './browser.mjs';
import { PAGES, STATES } from './pages.mjs';

const MOST = 8; const only = process.argv.includes('--long'); const b = await start(); await b.size(402, 874); let long = 0;
for (const at of [...PAGES, ...STATES]) {
  await b.open(`t=dark&shot=1&hold=1&${at}`); await sleep(350);
  const found = JSON.parse(await b.js(`(()=>{const out=[];const top=[...document.querySelectorAll('.sheet,.cover,.stack.in .page')].at(-1);const w=document.createTreeWalker(top,4);while(w.nextNode()){const e=w.currentNode.parentElement;const t=w.currentNode.data.replace(/\\s+/g,' ').trim();if(!t||!e.checkVisibility({visibilityProperty:true})||e.closest('svg,.whl'))continue;out.push(t)}for(const i of top.querySelectorAll('input[placeholder]'))out.push('['+i.placeholder+']');return JSON.stringify(out)})()`));
  const bad = found.filter((t) => t.split(' ').length > MOST); long += bad.length;
  if (!only) console.log(`${at || 'today'}: ${found.join(' | ')}`); for (const t of bad) console.log(`LONG ${at || 'today'}: ${t}`);
}
console.log(`${long} texts longer than ${MOST} words`); await b.stop(); process.exit(long ? 1 : 0);
