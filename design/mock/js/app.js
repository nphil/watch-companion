// The app: four places, one moment in time shared by them, and the addresses that open every page and state.
import { App } from './ui.js';
import * as D from './data.js';
import { Time } from './time.js';
import { now } from './state.js';
import { can } from './watches.js';
import { today } from './today.js';
import { activities, activityPage, trainingPage } from './activities.js';
import { apps, MAPS, appPage, sourcePage, mapsPage, APPS, SOURCES, STORE, jobs } from './apps.js';
import { watch, batteryPage, homePage, healthPage } from './watch.js';
import { alarmsPage, facePage, choosePage, listPage, screensPage } from './settings.js';
import { sleepPage } from './sleep.js';
import { pairing } from './pairing.js';

export function make(screen, q) {
  if (now.id === 'fresh' || now.id === 'new') [...APPS, ...MAPS].forEach((a) => { a.on = a.update = false; }); // nothing on the watch yet
  const app = new App(screen, [{ id: 'today', label: 'Today', icon: 'clock', make: today }, { id: 'acts', label: 'Activities', icon: 'route', make: activities }, { id: 'apps', label: 'Apps', icon: 'layout-grid', make: apps, dot: APPS[0].update }, { id: 'watch', label: 'Watch', icon: 'watch', make: watch }].filter((t) => t.id !== 'apps' || can('apps'))); // three places when no watch takes apps
  const css = getComputedStyle(document.documentElement); app.ts = +css.getPropertyValue('--ts') || 1; const x = document.createElement('i'); x.style.cssText = 'position:absolute;top:var(--top)'; screen.append(x); app.top = x.offsetTop; x.remove(); app.time = new Time();
  app.start = () => {
    if (now.id === 'new') { pairing(app, q.has('p') ? +(q.get('p').split('.')[1] ?? 0) : undefined); return; }
    app.tab('today', true); if (q.has('at')) app.time.set(D.NOW - +q.get('at')); open(app, q.get('p') ?? '', q); if (q.has('y')) setTimeout(() => { const s = app.stack.pages.at(-1).querySelector('.scroll'); if (s) s.scrollTop = +q.get('y'); }, 120);
    if (now.id === 'syncing') { screen.classList.add('syncing'); if (!q.has('hold')) setTimeout(() => app.stacks.today.pages[0].arrive(), 2600); }
  }; return app;
}
// ?p=   up | acts | hike[.point] | run | training | sleep | apps | app[.percent] | source | store | add | maps | glances | screens | sport | sounds | light | system | watch | which | battery | home | actions | health | alarms[.edit] | face | pair.0-3
function open(app, address, q) {
  const [name, sub] = address.split('.'); const tab = (id) => { app.tab(id, true); return app.stack.pages[0]; }; const on = (id, page) => { tab(id); return app.push(page, true); };
  ({ up: () => tab('today').lift(), acts: () => tab('acts'), hike: () => { const p = on('acts', activityPage(app, D.HIKE)); if (sub) p.scrub(+sub); }, run: () => on('acts', activityPage(app, D.ACTS[3])), training: () => on('acts', trainingPage()), sleep: () => on('today', sleepPage(app)),
    apps: () => tab('apps'), app: () => { const a = APPS[0]; on('apps', appPage(app, a)); if (sub) { jobs.start(a); if (!a.job.wait) { a.job.got = +sub / 100 * a.mb; a.job.stall = q.has('hold'); jobs.tell(a); } } }, source: () => on('apps', sourcePage(app, SOURCES[1])), store: () => on('apps', sourcePage(app, STORE)), add: () => tab('apps').querySelector('[data-go=add]').click(), maps: () => { on('apps', appPage(app, APPS[0])); app.push(mapsPage(app), true); }, glances: () => on('watch', choosePage(app, 'Glances')), screens: () => on('watch', screensPage(app)), sport: () => { on('watch', screensPage(app)); app.push(choosePage(app, 'Hike'), true); }, sounds: () => on('watch', listPage(app, 'Sounds')), light: () => on('watch', listPage(app, 'Backlight')),
    system: () => on('watch', listPage(app, 'System')), watch: () => tab('watch'), which: () => tab('watch').querySelector('.which').click(), battery: () => on('watch', batteryPage(app)), home: () => on('watch', homePage(app)), actions: () => on('watch', choosePage(app, 'Home actions')), health: () => on('watch', healthPage(app)), alarms: () => { const p = on('watch', alarmsPage(app)); if (sub) p.edit(0); }, face: () => on('watch', facePage(app)), pair: () => pairing(app, +(sub ?? 1)) })[name]?.();
}
