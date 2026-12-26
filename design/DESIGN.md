# Notch: how it looks and moves

This is the specification for the SwiftUI screens. The clickable mock-up in `mock/` shows every page and state in it; where words and mock-up differ, the mock-up wins. The name is a working name, written once in `mock/brand.js`.

**Look at it:** `node check/serve.mjs` (port 8181). On a phone it fills the screen; in a wider window it is a whole iPhone with a list of the special days beside it.

| Address option | Meaning |
|---|---|
| `t=dark` or `light` | colours |
| `state=` | `new`, `fresh`, `nosleep`, `away`, `syncing`, `nohome`, `early` (no Store and no Home actions), `simple` (a watch that can do less), `two` (two watches); none is a normal day with a full watch |
| `p=` | a page: `up` (pull-up open), `acts`, `hike`, `run`, `training`, `sleep`, `apps`, `app`, `source`, `store`, `maps`, `add`, `watch`, `which` (the list of watches), `battery`, `home`, `actions`, `health`, `alarms`, `alarms.0` (editing), `face`, `glances`, `screens`, `sport` (one activity's screens), `sounds`, `light`, `system` (the page built from what the watch sends), `pair.0` to `pair.3` |
| `text=2` | 200 % text |
| `at=430` | Today turned back by 430 minutes |
| `y=300`, `hold=1`, `shot=1` | scrolled down, running things held still, no mock-up controls |

## The app in one view
Four places at the bottom, three when no watch takes apps, always in this order: **Today** (clock), **Activities** (route), **Apps** (grid, a gold dot while an update waits), **Watch** (watch). Each keeps its own pages and scroll position. Touching the place you are in goes one page back, or to the top; on Today it goes to now.

One idea runs through it: **the ring**. A day lies around a clock, an activity is a ring, a widget's battery is a ring; on its own page the watch is the round thing. Settings and lists are plain rows. Back always goes to the parent page.

| Page | What a person comes to do |
|---|---|
| Today | See how the day is; turn the clock to see an earlier moment |
| Sleep | See how the night was |
| Activities | Open what he just did |
| One activity | See where he went, how far and how hard |
| History | Bring years of the old account in, take all recordings out |
| Training | See whether he is ready today and on track this week |
| Trends | See what has changed in the body and in training, over months and years |
| Apps | Update an app, open one, get a new one |
| Watch | See the battery, find the watch, change a setting |
| Battery | See when it needs charging |
| Home Assistant, Apple Health | See that it is connected, choose what is sent |

Each takes one obvious tap from its place in the tab bar.

## Today
Nothing on Today scrolls, and nothing is added to it. From top to bottom:
1. **Header**, 52 high: the day shown ("Today, Dec 22"), a small status glyph only while it applies, and beside it **Now**, only when turned back. The right side belongs to the round window.
2. **The clock**, with the last hours around it.
3. **Heart, Energy, Stress**: three buttons, 14 below the clock. They choose what the bars show. A watch without one of them gets Steps instead (see What the watch can do).
4. **The rest of the day**, a sheet that rests 16 below the buttons, behind the tab bar.

`look/` is this page as a sample, with every clock and theme: `node design/check/serve.mjs`, then `/look/`. For the clock it is the reference, not `mock/`, which still shows the ring that came before.

### The clock
A real clock: twelve hours, an hour hand, a minute hand and, at this moment, a second hand that ticks. The dial never moves. Its size is `min(width - 56, 0.41 x height, 352)`; lengths below are shares of its radius.

| Part | Where | Meaning |
|---|---|---|
| Bars | from 0.815 to 0.985 | The last **eleven hours**, each at its own place on the clock: at 4 the bar stands for 4 o'clock. 96 or 144 a turn, as the clock has it. They grow outward: heart (40 to 165 bpm), energy or stress (0 to 100), or steps in those minutes. The older, the paler; the last ones shrink and go where the gap sweeps over them. |
| **The hour after the mark** | always empty dots | What has not been yet. Nothing ever stands in the future. |
| Dots | same inner edge | No reading: later than the last data, before the first, or watch not worn. |
| Band | 0.785, at least 5 wide | Sleep as one line whose colour runs softly from stage to stage, or an activity in the accent colour, with round ends that stay inside their own time. A small moon on a night over 90 minutes, the activity's own sign on one over an hour. |
| Mark | across the bars, where the hour hand points | The moment shown, in the theme's loudest colour (`spark`). |
| Fact | under the middle | "Hiking", "Deep sleep", "Not worn", "2 hours ago", "Syncing", "Sunrise" at its minute. Otherwise empty. |
| Round window | at the clock's right shoulder, 8 clear of it, 84 across (74 on a narrow phone) | The value at the mark with its unit; for steps the day's total up to then. A tap shows the next measure. |

**Turned, the hands go along.** They follow the finger smoothly, as on a clock that is being set, and stay at the moment chosen; no figures take their place. Under the middle stands what is known, and away from now AM or PM before it, which hands cannot say. With the watch out of reach for a while the hands still tell the time; at the first movement the mark runs back to the newest reading and follows the finger from there.

**Nine clocks**, each with its own numerals, hands, ticks and shape of bar: Atelier (the usual one), Studio, Field, Roma, Deco, Diver, Pop, Disco, and Wheel: twenty-four hours without hands, turning under a mark at the top, twenty-one hours back. Numerals are outlines of real type (`tools/make_numerals.py`), only the digits a clock needs; all lengths are in hundredths of the radius (`App/Look/ClockFace.swift`, the sample's `faces.js`).

### What each touch does
| Touch | Result |
|---|---|
| Drag anywhere on the clock | The mark follows the finger's angle one to one, as an hour hand does: clockwise goes on in time. On the Wheel it is the other way round, the day itself turns. |
| Let go while moving | It keeps turning and slows down with a 325 ms time constant, coming to rest on a 5 minute step. |
| Past now, or past the first data | Rubber band of an hour and a half at the most, then back, also when a call or a swipe takes the finger away. Within 25 minutes of now it settles on now. |
| Touch while it turns | It stops under the finger. |
| Tap a bar | That moment glides to the mark, and the fact says what it is. In the empty hour, or in the middle: back to now. |
| Hold for half a second | **Look** opens. |
| Tap the round window, or a button below | Next measure. The bars grow into their new shape (0.38 s spring). |
| Now | Glides back to the last data, 0.38 s, or 0.56 s from far away. |
| Pull the sheet up | It stops 56 below the safe area; the clock fades and shrinks to 92 %. A pull down, or a tap on the header of the sheet, closes it. |

**Midnight and noon are no events.** Bars and nights run straight through them. Only the date in the header changes, at the moment midnight passes the mark, and it goes on for as long as there is data. The day the clocks change: the missing hour is dots; in the doubled hour the clock shows the second one. Days in another time zone keep the clock time of that place.

Haptics: turning clicks like a good dial, tight and strong enough to feel every step (a light tick an hour was too little). A short dry click for every bar that passes the mark, a heavier one for every hour, a dull stop on arriving at now and at the first data. Turned faster it clicks at half hours, then hours, never more than about 24 times a second: more is a buzz. It is quiet when it moves on by itself. A selection tick on changing the measure. The same clicks lead a finger along the night: every five minutes, harder where the stage changes, a stop at both ends (`Clicks`, `Clicker`).

Performance: all hours are drawn into one canvas for the moment shown, so nothing of another moment can be left over; bars of one strength are one stroke, some ten for the whole ring. Dial, mark and motif are drawn once and only turned or left alone. In the background nothing is read or drawn.

### Look
Held clock, or Watch > Look: a sheet of 238 over the lower part of Today, which stays usable and shows every choice at once. Three shelves, **Clocks**, **Light**, **Dark**; each a row of small pictures of a clock in its theme, the chosen one framed. A touch on Light or Dark shows Today in that theme, whatever the iPhone is set to; closing the sheet brings back what iOS says. One light and one dark theme are chosen; iOS decides which one shows. Any clock goes with any theme.

### Themes
Twenty light and twenty dark ones. A theme is a whole mood: ground, card and well, three inks, the accent, a loudest colour for hands and marks, all measures and sleep stages, two soft lights in the corners of every page, and on Today a motif drawn behind the clock (embers, sonar, fern, grooves, terrazzo and so on; two have none). `look/themes.mjs` is their only source. It lifts a colour until it can be read, checks every pair and writes `App/Look/Themes.swift`: ink 7:1, second and third ink and every coloured word 4.5:1, marks 3:1, on ground, card, raised and under both lights; heart, energy and stress stay apart. Rosé Dawn and Rosé Pine are the usual two, with the exact colours of before.

### The rest of the day
From waking until noon it begins with **the briefing**, one sentence at 17 medium with what is not as usual and what the day brings: "1 h 15 min less sleep than usual, HRV low, recovering until 3 PM, rain from 2 PM", or "All as usual, dry, 38° to 52°". Rules write it (`Briefing` in `ScreenData`), out of what was measured and forecast; it gives no advice, and what is not known is not mentioned. The same in eleven letters stands on the watch where a face has **Briefing** in a line ("Rain 2 PM"), all day long, and Siri says it ("Brief me with" and the app's name).

Then rows separated by hairlines, always about the day shown on the clock: name at the left, value at the right. **Sleep** with the night drawn small (opens Sleep), **Steps** with one bar per hour, floors and calories, up to the moment shown, today also the intensity minutes so far. Today only: **Vitals**, four measures each with a pale band for the usual range and a dot for now, and the row that opens Training (see there for what it says). While the sheet is up, the clock and the buttons behind it cannot be reached.

### VoiceOver
- The clock is one adjustable element, "Your day". Its value reads day, time, state, measure: *"Today, Dec 22, 9:00 AM, hiking, heart 132"*. Without a reading: *"Today, Dec 22, 4:30 AM, not worn"*. Watch out of reach: *"Today, Dec 22, 4:12 PM, 2 hours ago, heart 67"*.
- Swipe up or down: 30 minutes later or earlier. Actions: "Back to now", "Day before", "Day after".
- The round window is a button: *"Showing heart. Show energy"*. Bars, numerals and hands are hidden from VoiceOver.
- The value is announced when the clock rests, not while it turns.

## Sleep
The bar says Sleep; the big title is the length of the night, under it the watch's own sleep score (with the day, when it is not today). The page follows one chosen day and answers, in this order:

1. **The night** as a curve (see The night as a line) with start, middle and end time; a finger along it shows the stage and time in the title's place. Then the four stages with their length and a thin tick for the usual length (none without stages), and the day's naps as rows ("Nap, 1:10 PM to 1:40 PM", length).
2. **Last 7 nights** as bars from bedtime to waking, a nap as a small piece (tap a day to see it). A swipe pages back week by week, the title then naming the days; the month beside it opens a calendar to pick any night.
3. **Sleep need**: "7 h 12 m of 8 h 10 m" (night and naps) on a bar with a mark at the need; rows Sleep debt (what is missing over the last seven nights, only with five of them known), Need tonight (newest day) and Usual need (when it differs).
4. **Score**: the parts the watch gives (Duration, Deep, REM, Light, Awake, Restlessness, Recovery, Quality), each a full-width bar with its value.
5. **Through the night**: a strip each for heart rate, breathing, blood oxygen, stress and energy, with its highest and lowest written at the right; its value for the whole night ("Lowest 48 bpm", "95%, lowest 91%", "+54"), under a finger the value at that moment. One finger is at one moment in the curve and all strips; the time stands beside the section title. Then rows Awakenings, Restless moments, Skin temperature (away from normal).
6. **HRV**: last night's value with the watch's word (Balanced, Unbalanced, Low, Poor), the 7-day average, and 28 nights as a line on the balanced band; a finger moves along the nights.
7. **Regularity**: usual Bedtime and Wake-up time (the middle one of 14 nights) with how far they wander, and fourteen thin bars on a clock axis; a finger moves along them. Needs five nights.

What the watch does not give is left out with its title. A night with only start and end has the length, the times and a level line.

### The night as a line
One soft line, the deeper the sleep the lower: 140 high on Sleep, 64 in the row on Today. No blocks, lanes, axis or key. `NightCurve` in `Packages/ScreenData` works it out once for a night and a size, `NightGraph` draws it; `mock/js/night.js` holds the same figures.

| Part | Value |
|---|---|
| Depth, share of the height from the top | awake 0.22, REM 0.5, light 0.7, deep 0.96 |
| Softness | three running means, together 9.5 to each side on Sleep, 7.6 in the row. A mean never goes beyond what it is made of, so no stretch looks deeper or higher than its stage. |
| Stretches under 13 wide | lean towards the sleep around them, at least 40 % of their own depth |
| Awake | under 5 minutes a notch of 0.13 above the sleep around it, at least 7 wide, without colour; from 5 minutes at the awake depth, at least 15 wide |
| Line | 3.6 on Sleep, 3 in the row, its colour running from stage to stage; both ends fade over 14 (11) |
| Air | above the line, in the colour of light sleep, from nothing at the top to 16 % at the bottom |
| Without stages | level, at the depth and in the colour of light sleep |

**Held:** the stretch under the finger stands in the full colour of its stage with 50 % air, soft at both sides; the rest goes back to 42 % (60 % with increased contrast). A short upright mark, 3.5 wide in the text colour with an edge of ground around it, sits on the line. From stretch to stretch the light glides (0.2 s, critically damped), the mark stays under the finger. Only that is drawn again, never the night.

## Activities
It stays in the ring family. The reason: an activity is part of the day's ring, so opening it should feel like stepping into that ring; the round map leaves the whole route visible, where a wide map would crop it; and one gesture works on both pages.

1. Title, and at its right **Trails**, which opens the trail finder. Beside it, once some activity has a line, a round button with a map: everywhere walked (see The map of everywhere).
2. **The week**: seven circles, today at the right, sized by how hard the activity was; a rest day is a dot. Tap one to show it below.
3. **The chosen activity** as a ring, with name, day, distance and time. Tap opens it.
4. A card with the row **Trends** (once anything is stored), the row that opens Training (**Readiness, 72** or **Recovery, 34 h**), the row **Records** (once anything is stored), and the rows **Routes** and **Workouts** with how many there are. Without activities these rows stand above "No activities".
5. **Earlier**: the last ten, plain rows, newest first. A day with two activities shows the harder one in the ring and the other one here.
6. **All activities**, with how many there are.

### All activities
- On top **the year as a picture** in a card: the year (tap for a menu; a swipe there changes it), its time, distance and climb as three figures (a tap chooses what the bars show, time at first), twelve bars parted by sport in calm tones, and their names below. A finger on the bars reads a month into the same places, with a click for each; a tap scrolls the list to that month.
- A chip for each sport there is, when there is more than one. **Search** in the bar takes what people type: name, sport, month, year ("hike oct", "2024 run"). The picture follows both.
- **The list** month by month under a quiet sticky line, "October 2026" left and "14 h, 52 mi" right. Rows as in Earlier; a tap opens the activity with the same zoom. Swipe: **Delete**, asked once more. "No activities", "No results".

### Records
By sport group, one line each: label, value, date. **Farthest** or **Longest distance**, **Longest time**, **Most climb**, **Highest point**; runs also **1 mile**, **5 km**, **10 km**, **Half marathon**, **Marathon**, the fastest stretch of that length inside any run, pauses counted. Then **Days**: **Most steps**, **Step goal streak**, **Best sleep score**, **Lowest resting heart rate**. A tap opens the activity; a day's line has no arrow. A record of the last 30 days has a small gold dot. No medals, no praise.

### The map of everywhere
Opens over everything, like the trail finder. Apple's quiet map with the lines of all activities in one quiet colour of the accent family, no colours for sports. Every year adds its own lines, so a way walked in many years grows stronger; where somebody went a third time or more the line is stronger still and wider. It opens where most of the lines are; a button shows all. At the top: the cross, and as one, show all and the globe.

**Time** is a slim strip at the bottom over all years, a bar for the time spent each month. A finger moving along it shows the map as it was walked until that month, with the month above the finger's strip; it clicks at months, harder at years. Lifting it brings everything back. A tap on a year, or two fingers spread on it, leaves that year alone; the same tap, fingers together, or a tap on the map beside all lines brings all back. VoiceOver: adjustable, "Time", with the actions "Only this year" and "All years".

**A touch on a line** (within 22) marks it, the others step back, and a card stands above the strip: name, day, distance, time. Several there: "3 activities" and each, newest first. A tap on one opens the activity; back returns to the map as it was.

### Trends
Every measure against its own usual, a month at a time. Pushed page with Back. The large title is the month: **November 2025**, and for the running one its days, **Dec 1 to Dec 22** (a month younger than 15 days stays with the one before it).

**The months** stand side by side in a strip over all years, 76 high, a column each. A dot for every measure that had really changed then, in its colour, grows up from the line; a month where all was usual has one faint dot. A finger along the strip, or a tap, turns the whole page to that month, one to one, with a click for each month and a harder one at January, and it stays there. **Now** in the bar brings the newest back and is there only when turned back. VoiceOver: adjustable, "Month", *"November 2025, 3 changed"*.

**The rows**, 44 high, always in the same order: Resting heart rate, HRV, Sleep, Sleep score, Energy, Stress, Steps, Intensity minutes, Training load, VO2 max, Weekly time, Weekly distance, Weekly climb, Calories, Floors, Breathing, Blood oxygen. Name at the left, value at the right, and between them one pale lane through all rows, **Usual**, with Lower and Higher at its sides.
- What is as always is a quiet dot in the lane. What has really changed leaves it as a pill in the measure's colour with the difference, the further out the clearer the change. Neither is called good or bad.
- Usual is the median of the twelve months before the month shown. A change is real when it is larger than chance and than what a person would notice; the edge of the lane is that border. It needs four weeks from before; without them a row has its value alone.
- A measure without a value that month keeps its place, its name dimmed.
- Colours: heart for resting heart rate and HRV, light sleep for sleep and its score, energy, stress, sun for what is counted in a day, accent for training, dreaming for breathing and oxygen.
- Above the standard text sizes the lane's part of a row has its own line under name and value, and the words over the lane leave.
- VoiceOver: *"Resting heart rate, 52 beats per minute, 4 below usual"*.

**A row unfolds** from its place into its own page, and folds back into it. Large the average of the stretch, with the pill for a month that changed, and its dates. Then:
- **Month, 6 months, Year, All** (those the history is longer than). The newest month in sight stays; the line slides and grows into the other stretch.
- The line by day, by week (half a year and a year) or by month (more), with the usual as a pale band behind it: where eight of ten points of the twelve months before lay; for training load the watch's own band, **Optimal**. Steps, intensity minutes, calories and floors are bars from the ground, energy bars from the day's lowest to its highest. Days without the watch are dots between two parts of the line, never a zero.
- **A finger on it** shows each point in the head, with a click for each and a harder one where a week, month or year begins; letting go brings the average back. A tap holds a point for a moment.
- Below it all years, small, with the open stretch on them: a finger takes it along.
- What it is made of: for sleep Deep, REM, Light and Awake with a tick at the usual, for weekly time, distance and climb the sports.
- The stretch beside the one before it and the same a year before, on one track, a month with the usual behind them; for All, each year.
- **Highest** and **Lowest**, which show their point in the line when touched.

**The first weeks**, before anything is usual: the title is the days there are, without strip and lane; a row has a dot for each day, after a week a line, and its value. Unfolded: the same days, large, without switch and comparison.

Reduce Motion: the marks jump and one stretch fades into the other.

### One activity
Page with Back; no large title. The ring is `min(width - 24, 0.47 x height)`.
- **Bars** run clockwise from just after the round window (56 degrees) to just before the top (345 degrees), 144 of them, 40 deep. Colour is effort, in four steps: easy `quiet`, steady `steady`, hard `hard`, very hard `heart`. The mock-up starts them at 0, 112, 128 and 148 bpm; the app uses the person's own zones.
- **With a route:** distance runs along the ring, bar length is height, and the map fills the inside. A touch inside the ring, or the small round button with two arrows at the lower right of the map (VoiceOver: "Whole map"), opens the whole map. **Without:** time runs along it, bar length is heart rate, and the centre shows the average.
- The round window (29 %) shows the heart rate at the hand.
- **Finger on the bars** (the outer third of the ring): the hand follows, the dot walks the route, the map leans in, and the three figures below change from the whole (Distance 11.1 mi, Climb 2,620 ft, Time 5 h 39 m) to the moment (6.2 mi, Elevation 4,120 ft, 3 h 10 m). Letting go brings the whole back. Inside the ring the page scrolls as normal.
- Below, in this order: the name (a text field; emptied it brings back the watch's own), day and times, three figures, the trail, the strips, the splits, "Heart rate zones" with the time in each of the same four steps and colours, the figures, and the same way.
- **The trail** it was on, where a saved route fits: at least 60 % of the walked way within 60 m of it, or 60 % of the route walked; one named like the recording wins. A row with the route's small picture, its name, and **All of it** or how much of the route was walked (**84%**). A touch opens the route's page. Nothing fits: no row.
- **Strips:** heart rate, pace (speed for a ride), elevation and, where recorded, cadence, power and temperature. Full width, 96 high, each on its own scale with its highest and lowest written at it, the name at the left and the value at the finger at the right. By distance where there is a way, else by time; heart in the colour of its effort, elevation in the colour of its steepness, the others `quiet`. Pauses are thin gaps, a stop is a gap in the pace (smoothed over some 25 seconds), never a spike.
- **One finger place** for ring and strips: moving on a strip moves the hand on the ring, the dot on the map and every strip's value, and the other way round. It clicks like the night, harder at every whole mile or kilometre.
- **Splits:** every mile or kilometre, by the iPhone's units, the last shorter one marked with its length; per row number, pace (speed for a ride), a bar that is longer the faster, climb, average heart. The fastest full one is in the accent colour. **Laps** instead where the person pressed them (more than one that is not an automatic mile or kilometre lap), with a switch only when both exist. Without a way, the laps are Sets (Lengths for a swim); fewer than two show nothing. At accessibility text sizes a row has no bar and no columns.
- **Figures:** cards of label and value without headings, only what the watch recorded: moving and total time (when a minute apart), climb, descent, highest and lowest point, the longest climb (its metres and length, when over 50 m), how often a break of 3 minutes or more was taken and how long one stood still in all, average and best pace or speed; average and highest heart rate, calories, cadence, power, temperature from to; aerobic and anaerobic effect, training load, energy before and after, solar.
- **Same way:** shown from the second time on (same start within 200 m, length within 10 %, 80 % of the line within 60 m, same sport): how many times, best and usual time. A tap opens the list: date, time, and how much longer or shorter than this one.
- VoiceOver: the ring is adjustable, "Move along the activity", *"6.2 miles, 4,120 feet, heart 128"*; steps of 2 %. A strip reads its lowest and highest, a split row all its values.
- The menu in the bar: **Save as route** and **GPX file** (with times and heart rate) for an activity with a route, **Picture** (1080 x 1350: name, date, ring with map and figures, the app's name small; light or dark as the iPhone is) and **Delete activity**, which asks first and goes back.

**Training** answers "how am I today, and am I on track?". One big thing, the rest quiet; every card is there only with its values, in this order:
- **Readiness**, only with the watch's own score: today's number large (of an earlier day with its date), its course as a line with a dot, and under it what went into it as name, value and a quiet bar: **Sleep** (score), **Recovery** (the bar is full when none is left of the watch's four days; "Done" then; today "34 h, until Thu 2 AM"), **HRV** (dot in the usual band, as among the vitals). Level words are not shown: what the watch's codes mean is not known.
- **Recovery**: how far along it is and when it ends. Not when today's readiness says it already.
- Without a score, **Sleep** and **HRV** (with the usual range) stand side by side instead, without a total.
- **Training load**: eight weeks against the pale optimal band, and below it Long term and Ratio where the watch gives them.
- **Intensity minutes**: the week against its goal ("96 of 150"; 150 where the watch holds none), seven days as bars, and below them eight weeks with a line at the goal. Choosing a week shows its days.
- **Goal days** this week and **Days in a row**, only with a step goal.
- **VO2 max** with its course, and **Fitness age** where given.
- **Race times** (5 km, 10 km, Half, Marathon), only where the watch writes them.

A finger on any graph shows that day or week in the card's head, one to one, with a click for each step and a stop at both ends; letting go brings today back. VoiceOver: each graph is adjustable. Courses over days (readiness, VO2 max) have one switch, **3 months, Year, All**, at the top of the first of them, once there is more than three months of history. The row that opens Training says the first of: **Readiness** (today's), **Recovery**, **Training load**, **VO2 max**, an older readiness, **Intensity minutes**; with none the row and the page are not there.

### The whole map
The way of one activity on the whole screen. It grows out of the round map and shrinks back into it with the cross (with Reduce Motion it fades).

**The map** is the trail finder's: calm, with parking, camp sites and parks; the globe turns it into pictures from above. North is up, and the whole way is in sight above the panel. From the bottom up:
- the trail it was on: a wide pale line in the accent colour with an edge of ground;
- the walked way, 4.5 wide with an edge of ground, in the colour of what the panel shows: elevation by steepness, heart rate by effort, pace from `quiet` to accent;
- where it began (play) and ended (chequered flag), one sign where those are within 60 m; a small disc with a pause sign where one stood for 3 minutes or more; a mountain with its height at the highest point, if there was more than 100 m of climb;
- numbered dots every mile or kilometre, only as far apart as lets them be read and at most 12 in sight;
- the dot under the finger. The map moves only as far as the dot would otherwise leave what is free of it.

**What each touch does:** the way, a move of the finger's place there; a break, how long and when (*"12 min, 11:40 AM"*); the button with two arrows inward, which appears once the person moved the map, the whole way again; the cross, back.

**The panel** stands at the bottom as the trail finder's does (ground at 86 % over blur, rounded), one height, nothing to pull:
1. the activity's name, and at the right the trail's name with a signpost (the signpost alone where both are named alike);
2. three figures: **Distance, Climb, Time** (**Moving** with the moving time when that is more than a minute less); under the finger **Distance, Elevation, Time** up to there;
3. **Elevation, Heart rate, Pace** (Speed for a ride), only those recorded: it changes the graph and the colour of the way together;
4. the value at the finger, and small beside it the heart rate and pace of the moment;
5. the graph, full width.

The finger's place is the page's own: it clicks as on the page, and closing the map leaves ring and strips where the finger left it. VoiceOver: the graph is adjustable; breaks and the highest point are read out.

### Routes
Ways to follow on the watch. They stay on the iPhone and go to the watch only; Home Assistant and Apple Health do not get them. They come from **Find trails**, from **Draw on map**, as files opened in the app or shared to it (GPX, TCX, KML, KMZ, GeoJSON, FIT courses) or picked with **Add route** (+), or from an activity.
- **The list:** title Routes, newest first; each row a small picture of the line (north up), name, distance and climb, and a small watch for one that is on the watch. Swipe to delete, which also takes it off Outland's map. Empty: "No routes" and the button Find trails. A file without a line to follow, or one that cannot be read, answers "No route in this file".
- **A route:** the map in a circle as on an activity, the name (typing changes it), Distance, Climb and Time (walking, without a rest), the heights (see The heights of a way) and one button, all of it on screen without scrolling: with heights the map is 34 % of the screen's height, else 47 %. A finger on them moves the dot on the map, which leans in, as on an activity. A route without heights has a distance only.
- **The button** is its own progress, as for apps: **Send to watch**, a bar with percentage and cross, then "On watch" with a check. Where the route goes depends on the watch:
  - **With Outland on it: onto Outland's map.** "Preparing" (its turns are looked for in the maps), then Outland opens on the watch and takes it; until then "Open Outland on watch", out of reach "Waiting for watch". An Outland that is too old for routes is brought up to date first ("Update Outland" when that did not begin by itself). A new name goes to the watch by itself.
  - **Below the button a row Map** (Maps when there are several) says how the land along the route stands: a bar while the missing maps are made, "Waiting", a bar on the way to the watch, then "On watch". **Send to watch** starts that by itself, for about 100 km of way at once. A failure is told in the row ("No connection", "Not enough data here", "Try again") and never holds up the route. **Get** makes what is still missing and gives the route's maps the room on the watch before others; what finds none even so says "On iPhone".
  - The menu in the bar: **Open Outland on watch** while it waits, **Take off watch**, and **Add to Courses**, which also puts it into the watch's own list. That shows its progress in the button, then "Added to Courses". **Share** hands the route to other apps as a GPX file.
  - **Without Outland: into the watch's own list** (Courses). Out of reach it says "Sends when connected" and goes by itself later; queued behind a sync or an app "Waiting for watch". A failure: "Not accepted" or "No answer", with an arrow to try again. Once there, the bar has a menu with **Send again**. A new name makes it "Send to watch" again.
  - A watch that takes neither shows no button.

### Trails
Finding a trail near here or anywhere, and taking it along on the watch. It opens over everything, because it is a job of its own: Apple's map fills the screen, a panel stands on it, and the cross leads back. Opened from Activities, from Routes, from an empty list of routes, and by Siri or a shortcut ("Find trails", "Plan a hike").

**The map.** Apple's quiet map with parking, camp sites and parks; the globe button turns it into pictures from above. Every trail is a line 3 wide in the accent colour with an edge of ground, a dirt road is dashed. All of them are one drawing, so that the map stays smooth however many there are. A touch within 22 of a line opens that trail. The land under the panel does not count as shown: what is fitted into the map stands above it. After a search near a place the map is as wide as the land searched (25 km), so nothing in sight is missing.

**Four round buttons**, 46: the cross at the left; at the right, as one, where I am, drawing a route (two points and the way between them) and the globe. The compass appears below them only while the map is turned.

**The pill** between them says what can be done with the land in sight, and it is the search's progress:
| Face | When |
|---|---|
| nothing | the land in sight was searched: at least 70 % of its middle square |
| **Search here** | it was not. It never searches by itself while the map moves: that costs data |
| **Zoom in**, not a button | more than 45 km across |
| **Locating**, **Searching** with a bar and a cross | while it runs. The cross keeps what was found |

**The panel** is a system sheet with three stops: the field alone (84), half the screen, all of it. The map works under the first two. It is ground at 86 % over blur, not plain glass: that took the colour of whatever map lies under it, and the words lost their contrast.
- **Place or hike** at its top: typing pulls it up and lists places as Apple's maps know them, those in sight first. Choosing one moves the map there and searches.
  **A hike in one's own words**, typed or said into the keyboard: "easy loop under 5 miles near Bear Lake that I haven't done". As soon as the words ask for more than a place, a row in the accent colour stands on top and says what was understood in the words of the chips ("Loops, Easy, Under 5 mi, Not walked", and below it the place, "Near me" or "Here"). A touch, or the keyboard's search key, sets the chips and searches. "Hikes near me" is "All trails". Lengths ("under 5 miles", "4 to 6 mi", "5 miles or less", "short", "long") and times ("two hours", at 2 mph with the climbs) are read by rules, not by a language model: a misread number sends people on the wrong trail. "Within 10 miles of" a place is how far away and sets nothing. A place that cannot be found stays in the field. By Siri: "Plan a hike with" the app's name; it asks "What kind of hike?".
- **Chips** only for what makes a difference here: **Length** (under 3, 3 to 6, 6 to 12, over 12 mi; 5, 10 and 20 km; or what somebody asked for), **Difficulty** (Easy, Moderate, Hard, Very hard: only then the heights of all trails are fetched, the nearest first, and each joins the list once it is known to fit), **Loops** (see below), **Dirt roads** (off at first: they are roads with a name), **Not walked** (only when some were walked and some not). The map shows what the list shows.
- **The rows**, the nearest first: the line's small picture, name, length, climb and how hard it is, all of them **the way people walk it**: a loop once, anything else to its end and back to the car, as every guide counts it; one way what is over 16 km (10 mi) long. A small sign before the length says which: a turning arrow, two arrows, one. Then how far away it is, behind the small arrow iOS uses for "from here". Climb and grade follow when the row is on screen, without moving anything. A check mark marks one that was walked (at least 80 % of it lies on the lines of activities), a bookmark one that is saved. Names on less than half a mile of path are left out. A trail that goes on beyond the land searched says "51.6+ mi".
- **Loops** shows the trails that are one and round trips over several trails, in one list, the nearest first. The round trips are put together from the trails, 2 to 12 mi or the length chosen, looked for around the person and where the nearest trails begin; meanwhile the arrow in the chip turns, and those of one place join the list together. They are named after the first two trails they follow ("Whiteoak Canyon and Cedar Run"). They are on the map, too, and are looked at, saved and sent like any trail.
- The list appears when the search is done; the lines on the map appear one by one. While it runs a list that sorts itself would move away under the finger.
- "No trails here", "No results" (the chips leave none), "Place not found", "No connection", "No location" or "No answer" with Try again, "Location not allowed" with Settings.

A walked trail's line on the map is the quiet tone of the same family instead of the accent. Which ones were walked is found after the search, and the list never waits for it.

**A trail** opens in the panel, at half height, and the map goes to it: its line 5 wide in the route's colour with a dot where it begins, the others back to 40 %. Back returns to the land that was in sight.
- The bar: Back, the name, under it "Moderate, one way" (or loop, or there and back); a bookmark that saves it to Routes and takes it out again; the menu with **Reverse** and **Share**, a GPX file for other apps.
- **Distance, Climb, Time**, the way people walk it, as in the list. A trail that can be reached by car at both ends begins at the lower one. Then the heights. Then the one button, **Send to watch**, which also saves it and from then on is the route's own button with its maps.
- **Walked** and the last day, which opens that activity; with 25 to 80 % of it walked, **Walked** and the share ("62%"). Nothing below that.
- **There and back**, a switch that is on at first (see the rows) and changes figures, heights and what is saved; not on a loop. **Directions** opens Apple's maps to where it begins. **Official trail** with the office's name ("U.S. Forest Service") for one that only the office has on its map and the open map lacks. Then the weather (see When to go).
- How hard it is comes from length and climb alone, by the rule of the U.S. National Park Service: Easy, Moderate, Hard, Very hard, in the four colours of effort.

**Drawing a route.** For a way of one's own: over several trails, or where the map has none. Opened with its round button, or in Routes with Add route, **Draw on map**. The map keeps its trails and its searches; a touch on it is now a place of the route.
- **A touch is answered at once:** a dot jumps up under the finger, 23 for the start and 15 for the others, with a dashed line to it. As soon as the way is known the dot moves to the trail it meant (within 22 of the finger, 60 m at most) and the line follows trails, paths and small roads. Beside all of them it goes straight over the land, dashed, so that nobody takes it for a path. Quick touches wait in line. A touch on the start closes the loop.
- **The panel** is low (186), so that most of the screen is map: Distance, Climb and Time grow with every touch, and below them stand three ways to go on: **Loop** back to the start, by another way if there is one ("No other way back" when it had to be the same), **There and back**, **Reverse**. The first two bring the whole route into sight. Pulled up come the heights, the name, **Send to watch** and the weather, as for a trail.
- **The bar:** Back, its name and under it "Moderate, loop"; **Undo**, one touch at a time; the bookmark; the menu with **Share** and **Clear**.
- **Its name** is that of the trail it follows, or of the two it is made of ("Cedar Run and High Ridge"), until somebody types another. Where no trail has a name it is "New route".
- **Private or closed** with its length stands below the heights when the map says so of more than 200 m. The route stays: many a gate only stops cars.
- **Nothing is lost:** it is still there when the page is opened again, until Clear, or until it was saved: then the next one begins. Changed after that, Save puts it in place of what it was.
- "Tap the start", then "Tap the next place", until there is a way. What goes wrong is said in a word and takes back the touch: "No connection", "No answer", and "Too far, tap in between" beyond 25 km.

Whose data it is stands at the end of the list and of a trail; **Map data** there shows the whole list. No other hiking service is named as a source, and there are no ratings, photos or reviews.

### The heights of a way
For a trail and a route alike. The line of heights, 96 high and 3 wide, coloured by how steep it is, up or down: easy to 6 %, steady to 12 %, hard to 20 %, very hard above. The ground under it is one soft colour, fading downwards; coloured by slope it was all stripes. At least 50 m fill the height, so a flat way stays flat. Above it stands from the lowest to the highest place, "1,720 to 4,340 ft".

**A finger on it** walks the way: the mark of the night's line under it, the dot on the map, the three figures say what lies behind it (Distance, Elevation, Time), and the line above how steep it is there, with an arrow up or down. It clicks as the night does, harder at every whole mile or kilometre. Letting go brings the whole back. VoiceOver: adjustable, "Height profile", *"2.1 mi, 4,120 ft"*, in steps of 2 %.

### When to go
For a trail and a route alike, below everything else of the page: the weather there on the days ahead, for exactly as long as the walk takes. Only where the weather service knows the place (the United States) and the way has heights, for they say how long it takes. Elsewhere, or without a connection, it is not there; a trail near here then has a row **Sunset**.
- **Warnings** first, the worst before the others, at most three: "Winter Storm Warning", "Until Wed 10:00 AM", the sign red for one that endangers life, else in the colour of hard. A touch opens the service's own text.
- **The days**, up to seven side by side: Today, Wed, Thu; the sky as a sign; how warm it gets on the walk, not at some other hour. So the days can be compared.
- **The time:** "10:30 AM to 1:04 PM", then what one gets on the way: "42° to 47°", the highest chance of rain behind a drop, the strongest wind, and "3 h 52 m before sunset". Gold and "after sunset" when the walk ends in the dark.
- **The day** as a drawing 118 high, from an hour before sunrise to an hour after sunset, on the place's own clock: the light as a soft ground with sunrise and sunset below its edges, the temperature as a gold line with its lowest and highest written at it, the chance of rain as bars from the ground up, 52 high for certain rain. The walk is a bar of its own length in the accent colour, with someone hiking in it.
- **A finger moves the walk**, from wherever it touches, one to one; it clicks at every quarter of an hour, harder at the full hour, and stops at both ends of the day. Let go, it falls into its quarter. A tap puts its middle there.
- **It stands where the weather is best**, until somebody moves it: dry before all else, then neither cold nor hot, no storm, and back before sunset; two hours after sunrise when all hours are alike. The day in front is the first that still has room for the walk.
- **Add to Calendar** opens iOS's own page for a new event with the name, the time and the place in it.
- Whose weather it is stands below it. VoiceOver: adjustable in half hours, "Start", *"10:30 AM to 1:04 PM, 42° to 47°, rain 19 percent, 3 h 52 m before sunset"*.

### Workouts
Planned training, made here and sent to the watch as a route is. It stays on the iPhone and goes to the watch only. It is made in the app, or comes in as a FIT workout file opened in it or shared to it.
- **The list:** title Workouts, newest first; each row a small picture of the shape, the name, and below it the sport's sign and the total: the time ("48 min"), the distance when every step goes by distance ("5.0 mi"), or the number of steps when a step ends by the button ("6 steps"). Swipe to delete. Empty: "No workouts". On top of it stands a field for **a workout in one's own words** ("10 min warm up, 5 x 3 min hard, 2 min easy"). While somebody writes, what it comes to stands below as a row of the list with a plus; a touch, or Return, keeps and opens it. Rules read it (`Workout.init?(_:)` in `AppCore`): times, distances, repeats, hard to easy, zones, paces, the sport. What is not understood whole shows no row; nothing is guessed. Siri takes it, too ("Plan a workout with" and the app's name). **New workout** (+) makes one and opens it: Run, "Intervals", warm up 10 min, 5 times 3 min in zone 4 and 2 min recovery, cool down 10 min. A file that cannot be read answers "Not a workout file".
- **The shape:** the steps as bars side by side, repeats drawn out. A bar's width is its share of the time, its height and colour the effort, in `quiet`, `steady`, `hard` and `heart`.
- **A workout:** the shape in a panel, the name (typing changes it), Time and Distance where they can be known (a "≈" before one that rests on an assumed pace), the same button as a route's, on screen without scrolling, then the steps.
- **A step:** a row with a mark in the colour of its effort, its kind, the target below it, the length at the right. A repeat is a row "Repeat" with "5x" and a stepper (2 to 99), its steps set in below, then a line that closes it. Repeats are never nested. Touching a step opens a sheet: **Kind** (Warm up, Go, Recover, Rest, Cool down), **Length** (Time or Distance on wheels, or Lap button), **Target** (None; Zone 1 to 5; Pace, from one to another). Drag to reorder, also into and out of a repeat; swipe to delete; a repeat without steps goes. At the end **Add step** and **Add repeat**, until the 50 steps a watch takes (a repeat counts as one beside its steps).
- **Sport** is a menu in the bar: Run, Ride, Walk, Hike, Row, Other. Once on the watch the same menu has **Send again**.
- Every change is kept at once; one on the watch says "Send to watch" again after it. Distances and paces follow the iPhone's units (mi and min/mi, or km).

Sending workouts, and routes into the watch's own list, is not yet proven on a real one.

## Apps
Only there when a watch takes apps. With two watches, one line under the title says which one the page is about.
1. Title.
2. **The update**, only while there is one: picture, name and one bright **Update** button. What is new stands on the app's page. The tab bar shows the number of updates waiting (the system's badge), which goes with them.
3. **The apps**, two columns, each as it looks on the watch, with its name; an app without a picture from its source gets the one the maker's store has for it, kept on the iPhone, and one neither knows is a plain disc with its initials (the disc also shows until a picture has arrived, which then fades in). The last tile is **Store**, once installing from it is proven; without it the grid ends with the last app and Sources follows.
4. **Sources**: one row per source with how many apps it has, then **Add source**. A row opens the source: its apps with a button each, a switch for automatic updates, Remove source (asks once). The store has a search field on top that filters by name and kind while typing, and says "No results" when nothing fits.
5. **Storage**: what is free on the watch, 20.6 MB free.

**The button is its own progress.** Get or Update turns into a bar that fills, with the percentage and a cross to stop, then "Installed" with a check; it never jumps or runs backwards. On Apps the badge goes at "Installed"; the Update card stays 1.3 s, fades, and what is below glides up. Out of reach it says "Waiting for watch" and starts by itself later. One success haptic when the app is on the watch.
**App page:** picture, name, maker, button, the app's own description (two lines at most; all of it at the large accessibility text sizes), pictures, what is new, its maps where it has them, size, Delete app (asks once). Automatic updates are set per source only. **Maps** are listed with their size and where they are (On watch, a percentage, On iPhone; one that is not fetched yet says "Open Outland on watch", or "Waiting for watch" out of reach); a map too big for the watch says "Close zoom from iPhone". Touching one offers Take off watch or Put on watch, and Delete map, with whom its data comes from. **Add map** opens a list with a search field, the same button, and the same credits under it. **Map around me**, above it and in the same style, makes a map of the ground around the iPhone: iOS asks once for the location (while using the app, one reading), then the row carries the progress with a cross ("Locating", then a percentage) and the finished map stands in the list and goes to the watch like the others. Leaving the page does not stop it; in the background it goes on as long as iOS allows. Without success the row says why: "Location not allowed" (opens Settings), "No connection", "Not enough data here" or "Try again". The button is there only where the app can make maps.
A failure stands on the button in two or three words with an arrow to try again: No connection, Watch full, Too many apps, Not accepted, Not installed, Cut off, Wrong file, Damaged file, Not a source, Update this app.
**Add source** is a sheet: a field for the link, Paste and (where there is a camera) Scan code, and Add. Add says "Adding" while the source is read; it then stands in the list, or the sheet says what is wrong. While the field is empty, Add is grey and touching it opens the keyboard.

## Watch
One page, no segments: what you check first, then what you do now, then everything you can set, in one plain list where nothing is hidden.
1. **Title**: the watch's own name, exactly as it reports it. With more than one watch it carries a small arrow and opens the list (see A second watch).
2. **The watch**, as it really looks (see The watch, drawn), in the middle of the page with the face it shows now; the face's name with an arrow stands under it. A touch on either opens **Faces**. While the shown face is not known, "Faces" stands there. Beside the name "Not connected", "Connecting" or "Syncing" while true, else nothing, so that nothing on the page ever moves; away, the watch pales. A watch without our faces has no picture.
   **Battery**, one card under it: the percentage large, days left at the right with an arrow, and a line 14 high as long as the charge, cut into the days it still lasts. The accent of energy, gold from 20 %, red from 10 %. It opens **Battery**. The days need a few days of our own battery record; until then the card has the percentage and an uncut line, and opens nothing.
3. **Find watch**, one button over the full width. It turns into **Stop** while the watch rings, for up to 30 seconds.
4. **Sync**: Home Assistant, then Apple Health, each with the time it last got something, or "Not connected" with a gold clock. Then **History**.
5. **Settings**: the watch's own first settings page (here Sounds, Backlight, System; Alarms, Watch face, Glances and Data screens as the watch lists them) under the names the watch gives them, then **iPhone notifications** with its choice, and **Calendar**, a switch that is off at first: the watch shows the iPhone's events. Under it stands "Not allowed" while iOS refuses. The last row, **Find iPhone**, rings the iPhone for six seconds the way the watch does, on silent too: Test, and Stop while it rings. A row shows its current value at the right, below the name when both do not fit, and follows a change at once. **Notifications** says what comes through, in the watch's words: "Calls, Texts, Apps", or "Off". No row leads to a page with nothing to set. The rows are kept from last time; without the watch they are dimmed like Find watch.
6. Software. Then **Look** with the name of the chosen clock (opens Look over Today), Test, Add watch.

A change is made at once on the phone and sent by itself. If the watch refuses or does not answer, the row goes back, and the watch's own words are shown when it sends any.

A page of 25 rows or more, like the hundred activities to add, has a search field; without a match it says "No results".

**What is on the watch** (activities, data screens, glances, controls) is added, removed and put in order on the watch's own pages. A button the watch offers for a page stands in the bar under its word ("Edit"). Taking an activity off is a red row at the end of its page, in the watch's words, and always asks first. A list to put in order is the system's list with its handles showing from the start; removing is offered only where the watch allows it; several lists stand each under its title. Nothing on any page removes or syncs the watch itself.

**History** (row on Watch under Sync; "since Mar 2021" once something is older than a month): First day, Activities, Nights, Days; the button **Import** takes the maker's export (ZIP) or a .fit file, shows its percentage with a cross, then one short answer ("412 activities, 1,130 nights", "Nothing new"). Below, a link to the maker's export page, and **Export**, which shares every recording as one ZIP. Opening such a file in Files or Mail leads here.

**Battery:** day by day from the last charge to the day it runs out, dotted after today, with gold bars under it for how much light the solar cell saw each day. The watch gives no charge for that light, so the bars carry no number. A finger shows any day. Then Daily use.
**Alarms:** big time, days in words (Weekdays, Weekends, Every day), switch; tap opens a sheet with the wheel and the seven days. **Watch face:** the watch as it will look, in that watch's own screen shape and colours, choices under it. **Data screens:** one row per kind of activity, each opening its own list. **The watch's own pages:** the watch describes its settings to the phone, and one page draws whatever it sends: a heading, a switch, a value to choose from (its page has one check that moves), or a row that opens a further page. The names, their order and their number are the watch's, so nothing in this page may depend on them. Numbers, durations, times, dates and heights are picked on wheels on a sheet, texts typed in a system dialog, an action may ask first with the watch's words; long choices have their own page. A page without rows shows only what the watch says ("No Settings"). A page the watch crashed on is never asked again until it has new software, and its row leaves. Alarms and Watch face get their own pages later; until then they open like the rest. Glances and Data screens too, and fall back to this one if the watch describes them differently. **Lists that choose what the watch shows** (glances, data screens, home actions) use check marks under "Show on watch", never switches: a switch beside "Garage door" would look as if it opened the door. Tap a row to add or remove it. **A list of the watch's own** (its Controls) is the system's list with the handles there at once: each thing with its symbol and name, the system's minus where it can be taken off, and below, under the watch's own heading, what could join it, each with a green plus. A tap moves it up at once; if the watch says no, it goes back.

### Faces
**Faces:** every face as the watch would draw it now, in the watch's own glass, two in a row, in the groups Evening, Outdoor, Digital, Classic. Under each its name, and "On watch" with a check, or "Waiting" with a gold clock. A touch opens it, growing out of its picture.

**A face in one's own words** ("Mountains, heart rate, sunset, white") is written in the field on top, or said to Siri. While somebody writes, the faces that fit best stand in the place of the groups, at most four, each filled in and drawn that way. A touch fills the design in and opens it; nothing goes to the watch before **Use this face**, unless that design is the one on the watch. What has no place on a design stands under it: "No Stress, Tokyo". "On watch" stands there only when the watch shows it filled in just so. Rules read the words (`FaceWish` in `Faces`): values, marked values of the home and cities by name, their places ("bottom left", "in the round window"), looks (mountains, retro, elegant, hands, big), black or white, "no …", "only", "simple". Words that say nothing about a face are passed over; when none does, the groups stay. The field is the one of Workouts (`WordsField`).

**One face:** the watch as wide as the page, its strap fading out above and below. Every value that can be changed has a soft outline; a touch opens a list over the lower half with what can stand there, each with its present reading. The list stays open, the picture above changes at once, and a touch on another outline changes the list. Under the picture black or white, then the one button **Use this face**, then the same places as rows (the way for VoiceOver), and **City** while a second city is on the face.

Where Home Assistant is paired, a place that can show a value of the home has a section **Home Assistant** under the list: each marked value by its name there, with its present reading. With nothing marked it is one row, **Choose in Home Assistant**, which opens LibreWatch's page there; while Home Assistant does not answer it says **No answer**. A value that is no longer marked reads "--".

| The button | When |
|---|---|
| Use this face | another face is chosen |
| 40%, Waiting for watch, with a cross | the watch's half is being installed, the first time |
| Sends when connected | the watch is away |
| 60%, without a cross | the face goes over at once; about a second or two |
| Raise your wrist | the watch has it, and its face sleeps |
| Up to 3:12, counting, with the bar | only where the watch did not take it at once: it gets it when it next asks, every five minutes |
| Choose it on watch | the watch has it, and shows a watch face that is not ours. Under the button stands how, once: "Hold MENU, then Watch Face, …" |
| On watch | the watch said so |
| Not accepted | it still shows another after several tries; a touch tries again |

There is no spinner. A change of the face on the watch goes there by itself, and the button shows it going. While the page is open it finds out by itself when the watch shows the face.

**The picture** is made by the watch's own drawing rules, 176 x 176 pixels, always a whole number of screen pixels for each, never smoothed. Paper `#D6DBCD`, ink `#0F1215`: the display reflects, so it is never pure white, and its black is a trace lighter than the glass around it. It is drawn again once a minute and when a choice changes, with a cross-fade of 0.15 s; the old picture stays until the new one is there. Readings are the real ones; what the phone does not know (weather, elevation) shows a likely value. The outlines take the accent that suits the face's ground, not the page's; for the round window the watch's own ring turns to the accent, so that there are never two.

### The watch, drawn
`design/watch/draw.mjs` draws the watch from the front, traced to within a pixel or two of the real one in his colours: black case and strap, grey inner bezel, orange-red metal above and below the glass and around the round window, the printed and the cut words. No photo, no maker's name, letters of its own. It writes `watch.svg` and from it the app's one picture (`WatchFront`, 3 pixels a unit), which stays the same in both appearances. **Whole** (380 x 476 units, a unit is a pixel of the display): the Watch page and the page of one face. **Disc**, only the glass in a plain rim (257): where several stand side by side, the list of faces and an app's pictures. On a dark page it stands in a soft light of the accent, on a light one it throws a shadow; nothing about it moves by itself.

### Home Assistant
1. **One line**: "Connected" with the time of the last delivery, or "Not connected, since 8:41 AM" with **Try again** under it, which says "Connecting" and then the new time.
2. **Send**: a switch for each kind of reading.
3. **Receive**: Messages (a switch), and Home actions, a page of check marks under "Show on watch".

Nothing is lost and nothing has to be pressed: while home does not answer, the phone keeps everything and sends it later by itself. That is **never** shown on Today and never as an alert, because being away is normal.

### iPhone notifications
Which notifications of the iPhone's apps the watch shows: one choice on top, **All**, **What matters**, **None**. All and None only move the watch's own switch for apps. What matters first sends the watch one notification ("Only what matters from now on."); when the watch does not take it, the choice goes back and "Not accepted by watch" stands there for a moment. Until the watch has answered, "Waiting for watch" stands under the choice. The watch goes on showing everything until the first notification has come through Shortcuts, so there is never a gap. Everything else on the page belongs to What matters and leaves with it.
- **Before the first notification** a card with three steps stands there: Add to Shortcuts (hands over the ready-made shortcut), Pick apps, Turn on Automation, and under them a turning wheel with "Waiting for a notification". It goes by itself.
- **Today**: "7 shown, 31 held back", opens the list of the last two days: All, Shown, Held back. Each one stands with its app, time, title and two lines of its text; the sign of its kind has the accent colour when the watch got it, and is grey with the reason under it when not. A touch says what it really is, which teaches the sorting, or gives its app a rule.
- **Gets through**: a switch for each kind. On at first: Messages, Codes, Alarms, Deliveries, Calendar and travel, Money. Off: News, Social, Offers, Other. What nobody can tell gets through, as does Other when its app calls it time sensitive: nothing that matters may be lost.
- **When**: While iPhone is in use, on at first.
- **Apps**: those that have sent something, each By kind, Always or Never, and Choose apps, which opens the shortcut.
- **On the watch**: Calls and texts, the watch's own page. Those come from iOS by the watch's own switches and are never sorted.

### Test and Logs
The last row of Watch, **Test**, is for finding faults: checks that tick themselves off, numbers, Notifications (six numbered ones by every way, then a row of numbers to tick: Seen on the watch), Journal, Read settings, **Send report** (waits with "Reading settings" while pages are being read, then "2 of 3", then "Sent" or why not; without a log server it is **Share report** and the share sheet), **Logs**, Reconnect, Start over.
**Logs** is a plain system form: Server, Topic, Token (hidden; "None"), then **Send logs**, **Detailed**, one line **Status** and **Send test**, then **Reset**, which brings back what the build came with. Status is one of: Not set up, Off, Ready, Sending, Sent 12 s ago, Waits for the server, Refused, Refused: needs a token, Server said 404, or what is wrong with the fields (Not a server address, Needs https, Topic: letters, digits, - and _, Token has spaces). A server out of reach is normal away from home: no colour, no alert.

### Apple Health
Only the switches, one for each kind of reading the watch has given: Heart rate, HRV, Sleep, Steps and floors, Distance, Calories, Activities, Blood oxygen, Breathing. Under one that is on but forbidden in the iPhone's settings stands "Not allowed". Energy and stress are not in the list; Apple Health has no place for them.

## What the watch can do
The app is not made for one watch. Each watch comes with a list of what it can do; a page asks **"can it?"**, never "which watch is it?". `mock/js/watches.js` holds the lists.

**Every watch gives** heart rate, steps, sleep, activities and battery, and takes alarms and a watch face. The rest may be missing. What is missing leaves together with its row, title and switch, and what is below moves up. Nothing is dimmed, and no page says "not available on this watch".

| Missing | What happens |
|---|---|
| Energy score | Its button goes, **Steps** joins at the end. It leaves Home Assistant's list. |
| Stress | The same. Without both: Heart and Steps, two buttons. |
| Solar light | Battery: a lower chart without gold bars and their key. **Daylight on the ring stays**: it comes from place and date, on the phone. |
| HRV, breathing, blood oxygen | That row leaves Vitals, Sleep and Apple Health. Resting heart rate always stays. |
| Sleep stages | The night is one colour on the ring and a level line in Sleep, without the four lengths. |
| Floors | The day's row keeps calories. "Steps, floors" becomes "Steps". |
| Readiness | Its card leaves; recovery leads, with sleep and HRV side by side. |
| Training load | Its card leaves. With no other value of Training either, the row on Today and in Activities and the Training page leave. |
| Height | An activity shows heart bars alone; the climb comes from the map when there is a route. |
| Apps | The Apps place leaves the tab bar: three places, each wider. |
| Find watch | The button leaves; Sync follows the battery. |
| Any settings page | Its row leaves Settings. |
| Choosing parts of a face | The page shows the faces only. |
| Messages, home actions | Their rows leave; without both, so does Receive. |

**The switch under the clock** takes the first three the watch knows, in the order Heart, Energy, Stress, Steps. Heart and Steps always exist, so there are never fewer than two. The round window shows the chosen one.

**With more than one watch**, Today, Activities, Home Assistant and Apple Health show whatever any of them can do. The Watch place asks only the chosen watch.

### Where every row and button comes from
"Watch file": the watch hands over a file when it syncs. "Live": asked or told over Bluetooth, now. "Computed": on the phone, from the files. "Own app": our app, on the phone or on the watch. **A row without its value is not drawn**, no dash and no zero.

| Row or button | Comes from | Without it |
|---|---|---|
| Today: heart rate, energy, stress, steps, floors, calories | watch file; the newest value live | dots on the clock; the button or figure leaves |
| Today: sunrise, sunset | computed from date and place | no sun words |
| Today: Sleep; sleep stages on the clock | watch file | "Sleep, Not worn", or no row at all in the first hours |
| Vitals, their value | watch file | the row leaves; with none left, Vitals leaves |
| Vitals, the pale usual range | HRV: watch file; the others computed after three weeks | only the value |
| Recovery on Today, Activities, Training | watch file | the card leaves; the rows name the next value of Training, or leave |
| Sleep: length, stages, score, lowest heart rate | watch file | "Not worn" and the hours; no score, no line for it |
| Widgets and Siri | what the app stored last, handed over through the Keychain | "No watch"; a value that is missing leaves |
| Sleep: usual length, last 7 nights | computed | no tick and no key; empty nights |
| Activities: name, route, distance, climb, time, heart rate, calories, laps | watch file | the figure leaves; without a route the ring stands in the map's place |
| Heart rate zones | watch file, else computed | the part leaves |
| Training load and the Optimal band | watch file | the card, or the band and its key, leaves |
| Trends: a measure, its usual | watch file; the usual computed from the twelve months before | the row leaves when the watch never had it; no lane, no pill |
| VO2 max, fitness age | watch file; the course is our own record | the card leaves; one value alone has no line |
| Readiness, race times | watch file | the card leaves |
| Intensity minutes, goal days | watch file; the goal of 150 is ours | the card leaves |
| Apps: the installed ones, their size, delete | live | "No apps" |
| Storage | live, the free space alone | the row leaves |
| Apps: Update, Get, New in, Sources | own app, from each source | no card and no dot; "No apps" in a source |
| Store tile | own app; **not proven yet** | the grid ends with the last app |
| Maps, Add map, Map around me | own app on the watch (Outland) | that part of the app's page leaves |
| Battery percentage | live | no ring until the first answer |
| Days left, Empty, Daily use, the chart | computed from our own battery record | the card has the percentage and an uncut line, and opens nothing |
| Solar bars | watch file (light, not charge) | a lower chart without them |
| The watch with its face, Faces | own app on the watch: on it, or offered by a source | the battery's card stands alone |
| Next event on a face | the iPhone's calendar, switched on by choosing it | the value leaves the list while iOS refuses |
| Values of the home on a face | LibreWatch 0.2 or later, paired | not paired: no section; older: as with nothing marked |
| Find watch | live | the button leaves |
| Ring this iPhone (asked on the watch) | own app: iOS's alarm, else a notification | always there |
| Sync rows, Send | own app | always there |
| Receive: Messages | live | the row leaves; without both, Receive leaves |
| Receive: Home actions | own app on the watch, **comes later** | the row leaves |
| Alarms, Watch face, Glances, Data screens | live, drawn from what the watch sends; their designed pages come later | the row leaves |
| Sounds, Backlight, System and any other settings page | live, drawn from what the watch sends | the row leaves |
| iPhone notifications | own app: iOS hands them over through the person's automation; the watch's switch for apps, live | the row leaves for a brand without a known switch |
| Calendar | own app: the iPhone's calendar, sent when the watch asks | always there |
| Software | live | the row leaves |
| Add watch, connecting | own app, with the system's own sheet | always there |

**Never shown, because this watch cannot do it:** its flashlight switched from the phone, skin temperature (a watch with that sensor gets one more row on Sleep), charge gained from the sun, how a VO2 max compares with other people, and used or total storage. No control stands anywhere that cannot work.

### A second watch
- With one watch nothing about it is visible, except **Add watch** as the last row of the Watch place.
- With two, the title of Watch gets a small arrow. It opens a sheet: each watch with its battery, a check on the shown one, and Add watch, which leaves the page. Touching one closes the sheet and cross-fades the page in 150 ms. This choice changes only the Watch place.
- **Today is the person's day, not a watch's.** Two watches are never added together: for each stretch of time one counts. An activity belongs to the watch that recorded it; otherwise it is the one that was worn, and if both were, the one shown in Watch.
- Which watch it was is said in two places only, and only with more than one watch: a row **Watch** as the last fact of an activity and of a night.
- "Out of reach" on Today means that none answers. If only one is away, the Watch place says so for that one.

### Adding a watch
The app takes the watch the iPhone already holds, or finds one that waits to be paired; iOS asks once for Bluetooth and shows its own code. There is **no page to choose a kind** and none to compare numbers. Steps: Connect, Searching, Connecting, Connected. After 20 seconds of searching two lines appear: "Keep it near. Close other watch apps." and the kind's own help line. Why not Apple's accessory picker: `AGENTS.md`. "Look around" under Connect opens Today and Activities with made-up data, "Sample" beside the date; Watch then shows this page. A connected watch ends it.

**Names.** A maker's name appears only inside the name a watch gives itself. The maker's own shop is "Store". Home Assistant and Apple Health are named because the person sends data there.

**A new kind of watch needs** its list of abilities, its screen shape for the pictures, its help line, and how to find it. No page changes.

## Outside the app
Widgets, Lock Screen, Control Center, Siri. The same drawings and inks as the app, one number each, no titles: the drawing says what it is. Touching one opens its page.

| Where | What it shows | Opens |
|---|---|---|
| Today, small | the ring standing still: twenty-one hours of energy behind the mark, last night and activities on the band, the number in the middle, its symbol in the round window | Today |
| Today, medium | the same ring, and beside it heart rate, stress and steps | Today |
| Today, one line | symbol, energy, steps | Today |
| Sleep, small | length, score, the night as its line | Sleep |
| Sleep, medium | the same, with when it began and ended | Sleep |
| Sleep, Lock Screen | moon, length, the line | Sleep |
| Watch, small | the battery ring, days left | Battery |
| Watch battery, Energy, Lock Screen | iOS's round gauge | Battery, Today |
| Heart rate, Lock Screen | heart and number | Today |

- **Never a wrong "now".** Thirty minutes after a reading, its time ("9:41 AM", then "Mon", then "Dec 6") takes the place of the word under the number; the battery's after a day. A night gets its day in front of the score once the next one could be known. Never "2 hours ago": a widget stands still.
- **Without energy** the number is the heart rate, then the steps. A value the watch does not give leaves. Without a watch: the mark and "No watch".
- **No hour names, no daylight** on the small ring: too small to read. **No picture of the watch's face**: its clock would be wrong most of the time.
- **iOS colours it** (tinted, clear, Lock Screen, StandBy at night): then everything is white and only its strength counts. Bars, line, gauge and symbols take the tint; numbers stay white; stages are told by depth alone.
- **Locked iPhone:** health values, bars and the line are hidden where the person has iOS hide them. The watch's battery is not.
- **Control Center, Lock Screen, Action button:** Find watch, Sync. They work without opening the app.
- **Siri and Shortcuts:** find the watch, sync, one of five values as a short sentence with its number for the shortcut, use a face by name.
- **On its way to the watch** (app, map, route or workout with more than 20 seconds to go): sign, name, time left, share, a bar; then "On watch" with a tick for ten minutes. In the Dynamic Island the sign and a small ring; held, the same as on the Lock Screen. One at a time, no sound. A map made on this iPhone is called "Map around me" there: its own name says where its owner is.

The pictures `widgets-*` and `activity-*` show all of it at real size.

## Days that are not normal
A value that does not exist is left out together with its label. No empty chart, no dash, no zero that means "unknown".

| State | What is shown |
|---|---|
| **Before pairing** `new` | Full screen, no tab bar, no way past it. The mark, "Connect your watch", one button **Connect**. Then: "Searching", "Connecting", "Connected" with Done, Today. A cross goes back to the start. After 20 s of searching two lines of help appear (see Adding a watch). The same steps, with a cross that closes them, add another watch (see Adding a watch). |
| **First hours** `fresh` | The clock has bars only since pairing; the rest is dots, so it reads as a day that has begun. Turning back stops at the first data. The sheet shows Steps; sleep, vitals and recovery are not there until they have a value. Activities: "No activities". Apps: Store and the sources. Watch: the battery ring alone with its percentage, no days, no Battery page. |
| **No sleep recorded** `nosleep` | A stretch of dots while the watch was off, no sleep band. Turned there, the words say "Not worn" and the round window shows a crossed-out watch, no number. The sheet says "Sleep, Not worn"; the Sleep page adds from when to when; the seven nights leave that one empty. Vitals are left out for the day. |
| **Watch out of reach** `away` | The clock shows now; the bars end at the last data, with dots after it, and "2 hours ago" stands under the middle. A quiet crossed-out watch stands beside the date. Turned back, the button says **Latest** instead of Now. On Watch: "Not connected"; Find watch and the watch's settings rows are dimmed and answer "Watch not connected". Under 15 minutes nothing is shown. |
| **Syncing** `syncing` | The last data stays, with "Syncing" and the small turning glyph beside the date. When the rest has arrived its bars appear. If a finger is on the clock, or it was turned back, it stays where it is. |
| **Home not answering** `nohome` | Today is unchanged. Only Watch and the Home Assistant page say "Not connected". |

Opening the app starts a sync. Pulling down on Activities, Apps or Watch asks for one: the glyph fills with the pull, turns, and answers once with "Up to date" or "Watch not connected". Apps reads the sources as well, and says "No connection" when one does not answer. While an app is on its way to the watch, the sync follows it. One that is not done after 30 s goes on by itself, and the pull ends without an answer: "Up to date" is said only when it is true.

## Shared rules
**Colour.** All colours come from the two themes in use (see Themes); what follows names them for the usual two, Rosé Dawn and Rosé Pine. Heart is rose, energy and battery teal, stress peach, sun gold, the accent is for the one main button and for selection, `s0` to `s3` are awake, light, REM, deep: peach, periwinkle, lilac, blue, the same on the graph, the ring, the dots and the bars, with a stronger set for increased contrast; the depth of the line tells the stage without colour. `quiet`, `steady` and `hard` are how hard an effort was; `quiet` is also what stands beside a chosen bar. Text keeps 4.5:1 and marks 3:1 on background and card.

**Type.** SF for all interface text (Inter stands in on the web), Manrope for titles and big figures, tabular digits.
| Use | Size and weight |
|---|---|
| Page title | 33 semibold |
| Activity name | 27 semibold |
| Three figures | 24 semibold |
| Section title | 20 semibold; inside a card 19 |
| Body, row | 17, the value at the right; a second line, 14, only where it is a value (a date, a size) |
| Button | 17 semibold |
| Tab name, hour name | 11 to 12 |

Everything grows with Dynamic Type. Above about 1.4x, rows put their value on a line of its own. Titles stop growing at 1.35x, the figures in the clock's middle at 1.1x, because they would touch: give the clock a large content viewer. Changing figures sit in fixed frames, so nothing jumps.

**Space.** Steps of 4, 8, 12, 16, 20, 24, 32. Page edge and card inset 16 to 18, between cards 12, above a section title 30. Radii: sheet 36, Today's pull-up 32, card 24, tile 20, control 14, buttons fully round. Rows at least 60 high, buttons 50, nothing to touch under 44.

**Glass** only for what floats: tab bar, round buttons, sheets, toasts. Cards are solid. No glass on glass, no bright rims. What has focus is raised, never outlined.

**Motion.** The finger leads one to one. Letting go starts from its speed, and a new touch takes over midway.
| What | Value |
|---|---|
| Press, colour change | 120, 150 ms |
| Small control, page, sheet | critically damped springs, response 0.26, 0.38, 0.42 s |
| Changing place in the tab bar | cross-fade 120 ms, the lens glides 0.30 s |
| Swipe back | from anywhere that does not itself move sideways; done past 42 % of the width or with speed |
| Reduce Motion | cross-fades only, 100 ms; the clock jumps instead of gliding |

Nothing moves at rest but the second hand. A frame must fit 120 Hz.

## Words
Titles, names, values, units and buttons. Nothing explains, greets, praises or advises. A line of help stands only where a person would be stuck (which button to hold while connecting) or would lose something (before deleting), and stays under eight words. No second line under a row unless it is a value. Words are the ones the iPhone's own apps use. What only a screen reader needs is spoken, not shown.

| Where | The words |
|---|---|
| Places | Today, Activities, Apps, Watch |
| Today | Now, Latest; Heart, Energy, Stress, Steps; bpm; Sleep, Steps, floors, cal, Vitals, Readiness or Recovery, intensity min |
| On the clock | Hiking, Running, Walking, Strength; Awake, REM sleep, Light sleep, Deep sleep; Sunrise, Sunset; Not worn, 2 hours ago, Syncing |
| Look | Clocks, Light, Dark; the names of clocks and themes |
| Briefing | 1 h 15 min less (more) sleep than usual, resting heart rate high, HRV low, breathing fast, blood oxygen low, All as usual; recovering until 3 PM (tomorrow, Sunday); rain, snow, freezing rain, thunderstorm from 2 PM, until 4 PM, all day, dry; on the watch Sleep -1:15, Pulse high, HRV low, Breath fast, Oxygen low, Ready 3 PM, Rain 2 PM, Dry 4 PM, Ice, Storm, Snow, 9:30 Dentist |
| Vitals | Resting heart rate, Lowest heart rate, HRV, Breathing (breaths/min), Blood oxygen |
| Sleep | Score 86, Score; Deep, REM, Light, Awake, usual; Nap; Last 7 nights, Dec 1 to Dec 7; Sleep need, Sleep debt, Need tonight, Usual need, With naps; Duration, Restlessness, Recovery, Quality; Through the night, Heart rate, Breathing, Blood oxygen, Stress, Energy, Lowest, Awakenings, Restless moments, Skin temperature; HRV, Balanced, Unbalanced, Low, Poor, 7-day average; Regularity, Bedtime, Wake-up |
| Activities | Trails, Recovery, Records, Routes, Workouts, Earlier, All activities, No activities |
| All activities | Search, Time, Distance, Climb, Hike, Run, Ride, Walk, Swim, Strength, Other, Delete, No results |
| Records | Farthest, Longest distance, Longest time, Most climb, Highest point, 1 mile, 5 km, 10 km, Half marathon, Marathon, Days, Most steps, Step goal streak, Best sleep score, Lowest resting heart rate, New, No records |
| Map of everywhere | Close, Show all, Satellite, Map, Time, All years, Only this year, 3 activities; Map of activities |
| Trails | Place or hike, Here, Cancel, Search here, Zoom in, Locating, Searching, Stop, Near me, Draw route, Satellite, Map, Close; Length, Any length, Under 3 mi, 3 to 6 mi, Over 12 mi, Difficulty, Any difficulty, All trails, Loops, Loop, Dirt roads, Not walked, Walked; Easy, Moderate, Hard, Very hard; No trails here, No results, Place not found, No location, No connection, No answer, Location not allowed, Settings, Try again |
| One trail | Moderate, one way (loop, there and back); Distance, Climb, Elevation, Time; Send to watch, Preparing, and a route's words; There and back, Directions, Official trail, Sunset, Save, Saved, Reverse, Share, Map data, Done |
| Drawing a route | New route, Tap the start, Tap the next place; Loop, There and back, Reverse; Undo, Save, Saved, Share, Clear; Private or closed; No other way back, Too far, tap in between, No connection, No answer; the words of one trail |
| When to go | When to go; Today and the short days; 10:30 AM to 1:04 PM, 42° to 47°, 19%, 7 mph, before sunset, after sunset; Until Wed 10:00 AM, Done and the weather service's own warnings; Add to Calendar; National Weather Service |
| Routes | Add route, Find trails, Draw on map, Open file, No routes, Delete, No route in this file, Not saved |
| One route | Name, Distance, Climb, Elevation, Time, Send to watch, Preparing, Open Outland on watch, Waiting for watch, Update Outland, Sends when connected, On watch, Not accepted, No answer; Map, Maps, Get, Waiting; More, Open Outland on watch, Take off watch, Add to Courses, Add to Courses again, Added to Courses, Send again, Share |
| Workouts | New workout, No workouts, Delete, Not a workout file, Not saved, 6 steps |
| One workout | Name, Time, Distance, the button's words as for a route, Repeat, Repeat times, 5x, Add step, Add repeat, Sport: Run, Ride, Walk, Hike, Row, Other; Send again |
| One step | Step, Cancel, Done, Kind: Warm up, Go, Recover, Rest, Cool down; Length: Time, Distance, Lap button, Minutes, Seconds; Target: None, Zone, Pace, From, To |
| One activity | Name, Distance, Climb, Elevation, Time; Heart rate, Pace, Speed, Cadence, Power, Temperature; Splits, Miles, Kilometres, Laps, Sets, Lengths; Heart rate zones: Easy, Steady, Hard, Very hard; Moving time, Total time, Descent, Avg pace, Best pace, Avg speed, Max speed, Avg heart rate, Max heart rate, Calories, Avg cadence, Avg power, Aerobic effect, Anaerobic effect, Training load, Energy, Solar; Same way, 4 times, Best time, Usual time; More, Save as route, GPX file, Picture, Delete activity |
| History | First day, Activities, Nights, Days, Import, Stop, Get it from Garmin, Export; since Mar 2021; 412 activities, 1,130 nights, Nothing new, Up to date, Stopped, Damaged file, No recordings in this file, Not a whole ZIP, iPhone is full, Could not read it, Export failed |
| Training | Readiness, Today, Sleep, Recovery, Done, HRV, Training load, Long term, Ratio, Optimal, Intensity minutes, of 150, Week of, Goal days, Days in a row, 8 weeks ago, This week, VO2 max, Fitness age, 5 km, 10 km, Half, Marathon; 3 months, Year, All |
| Trends | Lower, Usual, Higher, Now, the measures' names, bpm, ms, min, cal, /min; Month, 6 months, Year, All; Average, Optimal, Month before, 6 months before, 12 months, Year before, Highest, Lowest; No data |
| Apps | Update, Get, Installed, Stop, Waiting, Waiting for watch, Store, Sources, My apps, Add source, Storage, 20.6 MB free |
| App, source, maps | New in 1.5, Maps, Add map, Automatic updates, Size, Delete app, Delete map, Remove source, Search, No results, No apps; Map around me, Locating, Location not allowed, Not enough data here; Link, Paste, Scan code, Add, Adding, Camera not allowed; On watch, On iPhone, Close zoom from iPhone, Put on watch, Take off watch; App, Watch face, Data field, Widget, Audio; No connection, Watch full, Too many apps, Not accepted, Not installed, Cut off, Wrong file, Damaged file, Not a source, Update this app, Try again |
| Watch | 19 days left, Find watch, Stop, Sync, Settings, Calendar, Not allowed, Software, Add watch, Watches |
| Faces | Mountains, heart rate, sunset, white (the field's example); No … (what has no place); Evening, Outdoor, Digital, Classic; On watch, Waiting; Sending; Use this face, Raise your wrist, Up to 3:12, Any moment, Sends when connected, Choose it on watch, Not accepted, Too slow for this watch; Hold MENU, then Watch Face, and the app's name; City; Black, White; the values under Body, Day, Weather, Outdoors and Watch: Heart rate, Energy, Steps, Moon, Next event, Second city and so on, and Nothing last; Home Assistant, Choose in Home Assistant, No answer, and the names and readings Home Assistant gives |
| iPhone notifications | All, What matters, None, Waiting for watch, Not accepted by watch; Only what matters from now on. (on the watch); Add to Shortcuts, Pick apps, Turn on Automation, Waiting for a notification; Today, 7 shown, 31 held back; Gets through, Messages, Codes, Alarms, Deliveries, Calendar and travel, Money, News, Social, Offers, Other; When, While iPhone is in use; Apps, By kind, Always, Never, Choose apps; On the watch, Calls and texts; Apple Intelligence, Off; Shown, Held back, Yesterday, Held back: Offers, Held back: app is off, Held back: iPhone in use, Watch was away; What it is, Always show, Never show; Such ones get through, Such ones stay back |
| Ringing the iPhone | Find iPhone, Test, Stop (the row in Settings); the watch's name, Stop (iOS's alarm); without alarms a notification: the watch's name, Find iPhone; iOS's question: Lets your watch make this iPhone ring, even on silent. |
| Settings | Alarms (Weekdays, Weekends, Every day, Once, New alarm, Edit alarm, Delete alarm), Watch face (Digital, Stacked, Analog; Top right, Bottom left, Bottom right), Glances, Data screens, Show on watch; on a value's wheel: Cancel, Done, h, min, s, cm; under a watch's message without a button of its own: OK; when a page does not come: Try again, Not connected; every other name in Settings is the watch's own |
| Battery | Charged, Empty, Solar, Daily use |
| Test, Logs | Test, Notifications, Send 6 notifications, 3 of 6, Seen on the watch, Done, Journal, Read settings, Send report, Share report, Reading settings, Packing, Sent, Server not reached, Too large, Could not pack, Logs, Server, Topic, Token, None, Send logs, Detailed, Status, Send test, Reset, and Logs' states above |
| Home Assistant | Connected, Not connected, Since 8:41 AM, Try again, Connecting; Send, Receive, Messages, Home actions |
| Connecting | Connect your watch, Connect, Look around, Searching, Connecting, Connected, Done, Bluetooth is off, Settings |
| Outside the app | energy, bpm, stress, steps; Score 86; 21 days left; No watch, No sleep yet, Not worn, No reading yet; Find watch, Sync; 12 min left, Sending, Waiting for watch, On watch, Not sent |
| Siri | Energy is 64. Energy was 64 at 9:41 AM. 7 hours 12 minutes. Score 81. 49 percent, 21 days left. Your watch is ringing. Syncing. |
| Short answers | Up to date, Watch not connected, No connection, Waiting for watch, Open Outland on watch, Source added, Source removed, Outland deleted, Not deleted |

"Energy" is our word for the watch's body energy score, whose usual name is a maker's trademark.

## SwiftUI pieces
| Piece | Use |
|---|---|
| Tab bar | system `TabView`, four or three tabs, badge on Apps |
| Pages | `NavigationStack`, large titles; an activity opens with a zoom transition from its ring |
| Watch face | `Image` without interpolation from `FacePainter`; lazy grid, zoom transition to one face; the values in a system sheet at half height that lets touches through to the picture |
| Clock | own view as described; one observable time value that Today's parts read |
| Themes | `Look`: every colour asks it, so whatever shows one is drawn again when the theme changes; `Ground` is what every page lies on |
| Activity ring | the same drawing code; the touch area is the outer ring only |
| The rest of the day | own sheet over Today with two stops; a system sheet would cover the tab bar |
| Map | MapKit with own route line; the mock-up's relief shows the wanted calm, not a source |
| Map of trails | `MKMapView`, all lines in one `MKMultiPolyline` a look; the panel a system sheet with three stops that lets touches through |
| Alarm time, switches, share | system wheel, `Toggle`, share sheet |
| Abilities | one set per watch, a union for the person's day; views take the set, never the model |
| Connecting | own page, Core Bluetooth behind it; iOS asks for permission and shows the code |
| Widgets | WidgetKit, one extension; small and wide ones are drawn by us, round ones are iOS's `Gauge`; still pictures made ahead |
| Buttons outside | `ControlWidget` with App Intents that run in the app |
| On its way | ActivityKit, updated by the app |
| New event | EventKitUI's own page: it needs no permission |
| Haptics | `Clicker` (Core Haptics) for the clock, the night, the heights of a way and the time to go, with the strengths in `Clicks`; `.sensoryFeedback` for a changed measure and for an app that is on the watch |

## Icon
`icon/`: a disc with a round bite holding a small lit disc: the ring and its round window, and a planet with its moon. Flat layers for Icon Composer (`background`, `background-dark`, `layer-*`) and three 1024 pictures. iOS adds shape, edge light and shadow. Inside the app the mark appears only on the connecting pages and as the small sync glyph. `node icon/render.mjs` draws the pictures again.

## Files and checks
`mock/js/app.js` puts the app together and holds the page addresses; `today.js`, `activities.js`, `apps.js`, `watch.js`, `sleep.js`, `settings.js`, `pairing.js` are the places; `state.js` the special days; `watches.js` the watches and their abilities; `ui.js` springs, pages and sheets; `time.js` the shown moment; `night.js` the night as a line; `art.js` small charts and watch screens. `css/tokens.css` colours, `shell.css` frame and controls, `today.css`, `pages.css`. All readings are made up.

In `check/`, with `CHROME` set to a Chromium, `pages.mjs` lists every page and state:
- `layout.mjs`: text off the side, cut, covered or hard to read, touch sizes, 200 % text, and the air around the time.
- `smooth.mjs`: every gesture, work per frame at normal speed and 4x slower. Limits: 5 ms and 1 % late frames, 16 ms and 12 %.
- `shots.mjs <folder>`: pictures; `sheet.py` puts them side by side.
- `press.mjs [address]`: presses every control on every page like a finger and lists what each one did. It fails when nothing changes, when something covers a control, when a row with an arrow opens nothing, and when Back or Close does not bring the page back as it was.
- `words.mjs`: every text on every page; fails on one longer than eight words.

`--broken` on the first two shows that they catch a bad page.
