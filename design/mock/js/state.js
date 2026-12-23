// The days that are not a normal day. The address picks one (`&state=away`); every page asks here what is known.
import { ACTS, DAY, NOW, NIGHTS } from './data.js';
import { own } from './watches.js';

export const STATES = { '': 'A normal day', new: 'Before pairing', fresh: 'First hours', nosleep: 'No sleep recorded', away: 'Watch out of reach', syncing: 'Syncing', nohome: 'Home not answering', early: 'Without Store and Home actions', simple: 'A simpler watch', two: 'Two watches' };
const today = (h, m) => 6 * DAY + h * 60 + m;
export const now = { id: '', first: 0, last: NOW, off: null, clock: '4:12' };
export function setState(id) {
  now.id = id in STATES ? id : ''; own(id);
  if (id === 'fresh') { now.first = today(14, 45); ACTS.length = 0; }                        // paired after the hike
  if (id === 'nosleep') now.off = [today(0, 0) - 115, today(7, 20)];     // off the wrist from 10:05 PM to 7:20 AM
  if (id === 'away') now.clock = '6:20';                                 // two hours after the last word from the watch
  if (id === 'syncing') now.last = today(15, 20);                        // the rest is coming over
}
export const has = (t) => t >= now.first && t <= now.last && !(now.off && t >= now.off[0] && t < now.off[1]);
export const night = (d) => (now.id === 'fresh' || (now.id === 'nosleep' && d === 6) ? null : NIGHTS[d]);
export const nights = () => NIGHTS.filter((_, d) => night(d));
