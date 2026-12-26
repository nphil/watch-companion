# Outland

The phone's half of Outland, the map app on the watch. The app is its only partner: it keeps the maps, puts them on
the watch and hands over missing pieces on the way. Swift and Foundation; builds on Linux; names no brand of watch.

What the watch asks and what comes back is described in `watch/outland/PHONE.md` of the notes repository. **Change it
there first**, then here and in the watch app.

```swift
let catalog = try await MapCatalog(from: app.maps, over: web)            // OfferedApp.maps of AppSources
catalog.search("northwood")                   // [OfferedMap]
catalog.update(of: shelf.maps[0].info)        // its newer version, if there is one; `get` replaces the old map
let shelf = try MapShelf(folder: folder)      // one per app
try await shelf.get(map) { share in … }       // downloads, checks, takes in; the watch gets it when it next asks
try await shelf.make(around: MapPlace(latitude: …, longitude: …)) { share in … }  // a map of any place on earth, see below
shelf.making                                  // how far that is, 0 to 1, whether the phone or the watch asked for it
shelf.maps                                    // [ShelfMap]: info, state (onPhone, waiting, sending(share), onWatch), isWhole
shelf.setForWatch(id, false); shelf.remove(id)
await shelf.addRoute(route, id: "…")          // a `WatchLink.Route` for the watch; the same id again replaces it, see below
shelf.removeRoute("…")                        // gone from the watch when it next asks
shelf.routes                                  // [ShelfRoute], newest first: id, name, added, state (waiting, sending(share), onWatch)
shelf.takesRoutes                             // nil: the watch has not asked yet; else whether Outland there is build 11 or newer
shelf.isWaitingForWatch                       // something to load or delete: a good moment to open Outland there
shelf.land(along: route)                      // RouteLand: the maps a route runs through, and around which places one is missing
shelf.bringFirst(ids)                         // these go to the watch before all others
shelf.pretendLoaded()                         // for made-up data: the watch has loaded everything
for await event in shelf.events() { … }       // .changed: read `maps` again; .note(text): for the journal
```

**Wiring it up:** put `MapShelf.host` into `LinkOptions.webHosts`, and answer each `WatchEvent.web(request)` at once,
on the link's own queue: `keeper.answerWeb(request, with: shelf.answer(request), now: now)`. It takes milliseconds and
no network, so it works while iOS has the app awake for a moment only.

- `MapFile` reads a map in place, without unpacking it. `Blocks` cuts it into what one answer holds, always the same
  way, so the watch goes on where it stopped, also days later.
- The watch gives an app 10 MB. The shelf plans at most 9: map by map in the order of `maps`, whole zoom levels from far
  to near. A map made here goes to the top, the others are in the order they were added. What does not fit comes piece by piece when the watch needs it, with the phone in a pocket and no
  signal.
- Every tile of a map is complete, also at the map's border, so overlapping maps fit together. In a block a map brings
  only its own tiles, as many bytes as were planned.
- Every map has close-ups next to it (`<id>.close`, `ShelfMap.hasCloseUps`): the outlines of the houses and the names of
  the lines at zoom 17, which the watch asks for tile by tile (`tiles`) when somebody looks that close. They are not part
  of the map: not of its id, its plan or its sizes. The plan says how many maps have them, so that the watch asks again
  once there are more.
- A map leaves the watch only when it was removed or replaced by a newer version here. Maps this phone does not know (the app was installed anew)
  stay.
- `PackingTrial` can find out whether the watch reads packed answers, and packed which way, on answers that do not matter.
  Off unless the app says `MapShelf(triesPacking: true)`: only with the owner's OK (given on 25 December 2026). Needs
  Outland 0.12, which tells a crash from being closed. A crash ends the trial for good, a refusal goes on to the next way
  at once, no word at all to a second try. The one try before, on 24 December, ended without a word and does not count.
  Pieces of maps are never packed.
  **Tried on 26 December 2026** (Outland 0.13, zlib): Outland crashed within 9 seconds of the packed answer and said neither
  `unpacked` nor `error`. 0.13 was new in the same start, so the answer is the likely cause, not the proven one. The app no longer asks for the trial.
- Every map carries the credits the app has to show (`MapInfo.credits`).
- The list of maps is a JSON file: `{"format": 1, "maps": [{"id", "name", "region", "made", "bounds": [south, west,
  north, east], "url", "bytes", "sha256"}]}`, addresses relative to it.
- `PretendPhone` (with `WEB`, a folder that keeps what came from the web, and `-make`; without `WEB` it has no web at all) is not part of the app: it lets the watch simulator talk to this code
  (`watch/tools/phone_server.py` of the notes repository). `-route <file>` (a `Route` as JSON; its id is the file's name),
  `-routes` and `-unroute <id>` handle routes.

## Routes

`MapShelf.addRoute` puts a route on the watch beside the maps (`Sources/Outland/Routes`). The words `plan` and `route` of
`PHONE.md` say what the watch gets, byte by byte.

- The line is thinned to 3 m and cut into at most 64 pieces of at most 250 points; a longer one is thinned less closely.
  A route that crosses the 180th meridian is cut there and keeps its longest part.
- Turns of the file (waypoints with a direction) are the turns. Without any, they are found in the maps on the phone:
  where another path or road branches off within 12 m of the line. The line's own direction only says which ways of the
  junction it takes (within 35°); angles and branches are those of the map's ways, so a wobbling recording does not
  change them. A bend without a junction says nothing, and going straight says something only where another way within
  60° looks right as well.
- When a map is added, removed or replaced, the turns of the routes in it are found again, in the background. A changed
  route is another content: the watch loads it and drops the old one.
- A route stays in the shelf folder (`<key>.route`, as it came, and `<key>.pieces`, what the watch gets) until it is
  removed.

## Trails

The second library, `Trails`, finds hiking trails in the same open map, and in the United States those that agencies have
besides, for any watch. It needs no app on the watch.

```swift
let finder = TrailFinder(keeping: folder)     // tiles stay there, up to 150 MB; a place for caches will do
for try await search in finder.trails(in: TrailRegion(around: place)) { … }  // search.share, .trails, .isDone; stops when nobody listens
try await finder.profile(of: trail)           // heights, up, down, seconds, grade; worked out once
try await finder.route(of: trail)             // a `Route` with heights, for the library and the watch
TrailFinder.credits                           // to be shown where trails are
trail.publisher                               // nil from the open map, else "U.S. Forest Service", "State of …"

try await finder.nearestWay(to: touch, within: 40)              // what a touch means: a trail, a road, a fork; nil: nothing there
try await finder.way(from: a, to: b, avoiding: [])              // a `Leg`: how somebody on foot gets there
try await finder.route(along: line, name: "Sunday")             // a `Route` with heights, spaced like that of a trail
for try await loops in finder.loops(near: place, metres: 5000...10_000) { … }   // round trips, the best first
```

- **What is a trail:** everything in the layer `transportation_name` that is a path or a track, and what belongs to a walking route
  (`iwn`, `nwn`, `rwn`, `lwn`). All pieces of one name, whatever their spelling, become one net (`TrailNet`).
- **One line out of a net:** the way between the two ends farthest from each other. When half of it or more is a ring, it is the
  way out to the ring, around and back; names like "Loop" need less of a ring. Spurs are left out.
- **Gaps:** up to 60 m are crossed (a road). Up to about 1.2 km the way over other paths and roads is taken (`WayFinder`), when it is
  no more than twice as long.
- **Ends:** a trail is followed beyond the land searched, up to 60 km; longer ones stay `isOpenEnded`.
- **Walked:** `walked(tracks, among: trails)` gives the share of each trail (by id) that lies within about 25 m of the lines of
  activities; there and back or a hundred times counts once. From `WalkedShare.whole` (0.8) a trail counts as walked, from
  `WalkedShare.partly` (0.25) as partly. A thousand tracks against 400 trails take about 0.2 s.
- **Direction:** from the end where a car park or a road is nearest, else from the west. A ring begins there, too.
  `canStartAtEnd` says that the other end would do as well: the app then starts at the lower one.
- **Climb:** heights every 15 m from the terrain tiles, steps below 3 m left out. Against the 10 m model of the U.S. Geological Survey
  that is 5 % too much on ten trails of 70 km. Time: DIN 33466. Grade: the scale of Shenandoah National Park.
- **Limits:** 800 tiles a search (about 55 by 55 km), four downloads at once, tiles are fresh for 30 days; without a network old ones do.
- Where most paths have no name (the Alps) the open map's tiles know only parts of the signed routes, and so does this.
- Nothing about a place, a tile or a name goes to a log.
- **Official trails** (`OfficialTrails`): the U.S. Geological Survey's National Digital Trails
  (`partnerships.nationalmap.gov`, public domain), where the 48 states, Alaska, Hawaii and Puerto Rico are. It is asked by
  squares of about 30 km, at most two at a time, while the map is read; a square is 50 to 600 kB, takes under a second and
  is kept for 90 days, longer without a network. Cancelling the search stops it. When the server fails or takes more than
  8 s, the search ends with the open map's trails alone. Their pieces join like the open map's, but no gap is bridged.
- **Which of them are added:** named ones of 500 m or more, without water and snow trails, of which less than half runs
  within 30 m of what the open map has by name. Not one whose name the open map has within 150 m, trail numbers aside
  ("Elk Trail #25" is "Elk"). One on a path that the map has without a name is added. A trail of which less than half and
  less than 2 km shows in the area cannot be judged, and is left to a search where it is.
- **Their names** are written as on a sign: "BEAR CK LOOP TRL #112" reads "Bear Creek Loop Trail", of "road - trail" the
  trail is taken.
- **In the net:** those that were added can be drawn along, and are parts of loops, once a search has found them: what of them is
  farther than 30 m from every way of the open map (`AllWays.add`).
- **What goes to whom:** the map and the heights as for every tile; the Geological Survey learns which square of about
  30 km somebody looks at, and nothing else.

**Ways** (`WayFinder`, `WaySearch`, `WayNet`): from touch to touch, and the gaps of trails.

- **The net:** every tile's paths, tracks and roads are cut where one can turn: where a line ends on another within 4 m (tiles leave out
  points), and where two cross or touch, unless one of them is a bridge or a tunnel (`Weave`). Tiles join at their edges.
- **Steps:** a path that ends up to 50 m before the next way leads there, straight over the land. Nobody drew that: `Leg.straight` says so.
- **What one likes** (cost of a metre): a trail with a name or a sign 1 (on a road 1.1), any other path 1.2, track 1.25, small road 1.8,
  larger ones 2.4 and 3.6, never a highway; straight over the land 10. Private or closed ways four times as much, closed roads never:
  `Leg.closed` says how much of it is. Half of the named forest roads in the southern mountains of the US are marked closed, for cars.
- **The search** (A*) loads tiles only as far as it walks, 40 to 150 at most by the distance, and none when the ways around the end are an
  island. No way at up to eight times the distance and some: the straight line. When a tile right between the two places cannot be had, it
  fails: a detour around a hole in the map is no answer.
- **Avoiding** what was walked: each metre of it counts 2.5 times, 20 m beside it as well. `Leg.repeated` says how much is walked again.
- **How good:** 200 random pairs each against the complete network of OpenStreetMap: in the mountains 198 the same to 2 %, in the Alps 177,
  in a city 186; every pair got a way. A few milliseconds; the first one on a new phone half a second.

**Loops** (`Rounds`): from each of twelve starts within 5 km (car parks at a trail, trailheads) the best way to every place; a stretch
between the ends of two of them closes a round. Kept are those with 40 % or more on trails that have a name, 35 % or less on roads and
25 % or less walked twice (or along the other bank of a stream), and of those that share more than 60 % the best one. It fails when it
found none and a part of the land could not be had. By itself it finds the round trips of the guide books in a national park, in about
half a second for 240 tiles from the folder.

Tried on land of 28 by 28 km: mountains with 71 trails (49 of them dirt roads), a city with 75, the Alps with 343; 3 to 6 s over the
network, 1 to 2 s from the folder. Official trails on about 25 by 25 km: forest mountains 9 added (42 km, almost all of it on
no path of the open map), a city 43 (61 km, mostly park paths without a name), a ridge in a national park 4 (4 km),
western wilderness 1 (1 km: the open map has that land well).

## Making a map of a place

`MapShelf.make(around:)`, or the watch's request `area`, makes a map of about ten miles by ten in a few seconds, on the
phone itself (`Sources/Outland/Making`), with its close-ups. No server of ours, no account; the two services below learn which tiles are
wanted, nothing else. **The map is named after the place it is of: neither its name nor an address goes into a journal.**

1. `AreaMaker` picks the whole tiles of zoom 12 around the place, two miles or more to every edge in the United States and
   a mile and a half at 60 degrees north, and fetches 64 tiles of the open map of the world (OpenFreeMap, zoom 14) and 16
   pictures of heights (Terrain Tiles on AWS, zoom 13); more only beyond that.
2. `VectorTile` reads the map's tiles. `OpenMap` takes from them what a small map in two colours shows. Most of that is
   leaving out: unnamed footways that run along a road are sidewalks (a city has twice as many kilometres of them as of
   streets), driveways, car parks and swimming pools; paths between houses are thin and only seen from near.
   A trail of a country's great network (`nwn`, `iwn`) becomes the bold line, under its short name (AT).
3. `Terrain` reads the pictures (`Inflate` unpacks them) and draws a contour line every 20 m.
4. `MapMaker` cuts, simplifies and sorts all of it into tiles of at most 4900 bytes, by the rules of the map maker of the
   notes repository (`maps/tools/build_map_pack.py`). A test holds the two together, byte by byte. **Change both.**
5. The close-ups come from the same tiles of the map (`MapMaker.closeUps`): every ring of the layer `building` that is 5
   units or larger, as lines of kind 10, so that nothing is drawn along a tile's edge; the longest outlines stay where
   there is no room. Each tile's houses are turned into bytes while it is read, so that the houses of a city are never held
   all at once. The Python maker makes none.

A map that has no close-ups (made by an earlier version, or downloaded) gets them by itself once the watch asks for the
plan: one map at a time, not while a map is being made, from the tiles of the open map only (no heights), within the same
limits, and after a failure not before ten minutes later.

**Limits of OpenFreeMap for apps** (openfreemap.org/tos, 19 December 2026), kept in `OpenSources`: at most 3000 tiles and
50 MB for one download, four at a time, each asked for by a person, with a User-Agent that names the app. So nothing here
may ever fetch a map by itself; the close-ups of a map that a person asked for or downloaded are the one thing fetched
later. Every map shows `OpenSources.credits`.

It throws an `AreaError` (`unreachable`, `tooLarge`, `nothingThere`, `notKept`) or, stopped, a `CancellationError`. One map
is made at a time: asking for another place stops the one before, asking for the same one joins it.

To look at a map without a watch: `echo "-make 38.57 -78.31" | WEB=/tmp/web PretendPhone FOLDER`, then
`maps/tools/draw_map.py FOLDER/*.outmap picture.png` of the notes repository.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Outland --scratch-path "$CODY_SCRATCH/o"
```

`Files/tiny.outmap` is written by the map maker of the notes repository from the made-up places in `tiny.geojson` (a copy
of `maps/tools/tiny.geojson`), so that the two sides cannot drift apart: one test reads it, another makes the same map
from the same places. Make it again when tiles change, and put its new SHA-256 into the test: `build_map_pack.py
maps/tools/tiny.geojson --bbox 45.000,10.000,45.010,10.012 --name Tiny --region Nowhere --credit Nobody --out …`
