// The watches, and what each one can do. No page asks which watch it is talking to, only `can('...')`.
// Every watch gives heart rate, steps, sleep, activities and its battery, and takes alarms and a watch face.
// `name` is what the watch calls itself; it is the only place a maker's name can appear.
import { BATTERY } from './data.js';

const INSTINCT = { name: 'Instinct 3 Solar', battery: BATTERY, software: '12.34', round: false,
  can: ['energy', 'stress', 'hrv', 'breath', 'oxygen', 'floors', 'load', 'apps', 'store', 'find', 'glances', 'screens', 'sound', 'light', 'system', 'messages', 'actions', 'parts'] };
const past = [100, 92.8, 85.6, 78.3, 71]; const next = Array.from({ length: 10 }, (_, i) => 71 - 7.2 * i);
const CMF = { name: 'CMF Watch 3 Pro', battery: { past, next, light: null, now: 71, days: 9, use: 7.2, charged: 'Friday' }, software: '1.0.62', round: true, can: ['stress', 'oxygen'] };

export const mine = { all: [INSTINCT], at: 0, get one() { return this.all[this.at]; }, get many() { return this.all.length > 1; } };
export const own = (id) => { if (id === 'simple') mine.all = [CMF]; if (id === 'early') INSTINCT.can = INSTINCT.can.filter((x) => x !== 'store' && x !== 'actions'); if (id === 'two') mine.all = [INSTINCT, CMF]; };
export const can = (x) => mine.all.some((w) => w.can.includes(x)); // the person's day: whatever any of the watches knows
// Who recorded it: said only when there is more than one watch.
export const from = { day: INSTINCT.name, night: CMF.name };
