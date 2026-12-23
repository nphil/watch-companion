# Notch: how it looks and moves

The name is a working name. In the mock it is written once, in `mock/brand.js`; the icons carry no letters.
Show it with `node check/serve.mjs` (port 8181, `/mock/`); it also passes on the page with the choices when `decide.mjs` runs on 8178. On a phone it fills the screen; in a wider window it is a whole iPhone scaled to fit. `?d=1|2|3&t=dark|light` picks direction and theme, `&p=` opens a screen (`sleep`, `hike`, `app`, `alarms`, `pair.1`).

## Three directions
| | Idea | Places at the bottom | Why these places |
|---|---|---|---|
| **1 Landscape** (recommended) | The day is a view. Heart and energy are hills, the sun stands where it really stood, sleep and steps are the ground. Drag sideways to go back. | Today, Activities, Apps, Watch | Four jobs, each one tap away; nothing is hidden inside something else. |
| **2 Dial** | The day is a ring turned under a fixed mark. A small round window shows one value, like the window on the watch. Today never scrolls; the rest is pulled up. | Today, Activities, Watch | Everything done *to* the watch, apps included, sits under one battery summary. |
| **3 Trail** | The week is one path walked down into the past. Wide path: fast heart. Further right: more energy. | Story, Apps, Watch | Activities and nights are places on the path, so they need no tab. |

In all three, time moves under the finger, the header says what was true then, and one button in one place, **Now**, goes back.

## Shared rules
**Type.** SF for all interface text (Inter stands in on the web), Manrope for titles and big figures.
Display 34 medium, title 24 semibold, headline 17 semibold, body 17, label 15, caption 12-13, nothing under 11. Figures use tabular digits. Everything grows with Dynamic Type; above about 1.4x, rows stack their value under the label.

**Space.** 4, 8, 12, 16, 20, 24, 32, 40. Screen and card inset 16. Radii: sheet 36 (follows the screen corner), card 24, tile 20, row 18, control 14, pill. Touch areas 44 or more, rows 56.

**Colour has jobs.** All values live in `mock/css/tokens.css`.
| Role | Dark | Light | Used for |
|---|---|---|---|
| accent | lilac | plum | the one main button, selection |
| heart | rose | deep rose | heart, activities, routes in light |
| energy | foam | teal | energy, battery |
| stress | peach | burnt orange | stress, awake, hard effort |
| sun | gold | amber | daylight, sun power, routes in dark |
| s0-s3 | four steps | four steps | awake, light, dreaming, deep |

Text keeps 4.5:1 and marks 3:1 on both canvas and card. Status is a glyph, shown only while it is true.

**Glass** is only for the layer you control with: tab bar, round buttons, sheets, toasts. Cards are solid. No glass on glass, no bright rims, no outlines for focus: the focused thing is raised.

**Motion.** Finger leads 1:1. Letting go starts from the finger's own speed; a new touch takes over mid-way.
| What | Value |
|---|---|
| press / label / card | 90 / 120 / 180 ms |
| small control, push, sheet | critically damped springs, response 0.26 / 0.38 / 0.42 s |
| throw | slows with a 325 ms time constant and rests on a sample |
| past the end | rubber band, never a hard stop |
| Reduce Motion | cross-fade, 120 ms at most |

Nothing loops at rest. Syncing is a small turning glyph; the last data stays on screen. Installing turns the button itself into its progress.

**Charts.** One idea per chart. Heart and height share the x axis and one needle, and the needle, the map dot and the figures are always the same moment. Figures sit in fixed frames so nothing jumps. No grid lines, no axis titles, three to five time labels. "Your usual" is a thin tick or a pale band. A value without data is left out, never shown as a dash.

**Words.** Plain and short: "Recovering", "Take it easy tomorrow", "Waiting for home". "Energy" is our word for the watch's body energy score, whose usual name is a Garmin trademark.

## Building it in SwiftUI
| Piece | Use |
|---|---|
| Tab bar | system `TabView`, 3 or 4 tabs, system glass |
| Pushes and swipe back | `NavigationStack` with large titles; the hike map uses a zoom transition from its card |
| Sheets | `.sheet` with `.presentationDetents` and grabber; the Dial's pull-up is a permanent sheet with two detents |
| Landscape view | `Canvas` drawn once per day into images, moved with an offset; one `DragGesture` feeding one time value |
| Dial | `Canvas` redrawn while turning, at most about 150 strokes in one path per colour |
| Trail | `ScrollView` with images of the path; `onScrollGeometryChange` gives the time |
| Hike chart, battery, sleep | Swift Charts with `chartXSelection`; `Canvas` where 120 Hz scrubbing needs it |
| Map | MapKit with own route overlay; the mock's shaded relief shows the wanted calm, not a map source |
| Alarm time, switches, share, pairing | system wheel, `Toggle`, share sheet, AccessorySetupKit sheet |
| Ticks | `.sensoryFeedback`: selection per hour, success when an app is on the watch |

## Icon
Three concepts in `icon/a`, `icon/b`, `icon/c`; **a** is recommended: a disc with a round bite holding a small lit disc, which is the watch's screen and window, and also a planet and its moon. Each has flat layers for Icon Composer (`background`, `background-dark`, `layer-*`), three 1024 pictures and a board. iOS adds the shape, edge light and shadow, so the layers have none. The same mark is used inside the app only on the pairing screen. `node icon/render.mjs` redraws everything.

## Checks
In `check/`, with `CHROME` set to a Chromium: `layout.mjs` (overflow, cut text, contrast on the real picture, touch size, 200 % text), `smooth.mjs` (gestures and work per frame, normal and 4x slower), `shots.mjs` (pictures). Give `layout.mjs` or `smooth.mjs` the word `--broken` to see that they do catch a bad page. The map relief is made once by `mock/build/map.py`.
