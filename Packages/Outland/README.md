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
shelf.isWaitingForWatch                       // something to load or delete: a good moment to open Outland there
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
- A map leaves the watch only when it was removed or replaced by a newer version here. Maps this phone does not know (the app was installed anew)
  stay.
- `PackingTrial` finds out whether the watch can read packed answers, and packed which way, on answers that do not matter.
  What it finds out comes as `.note` events, for the journal. Pieces of maps are never packed: a quarter less on the way
  is not worth a watch that chokes on them. One try without any word from the watch is the last.
- Every map carries the credits the app has to show (`MapInfo.credits`).
- The list of maps is a JSON file: `{"format": 1, "maps": [{"id", "name", "region", "made", "bounds": [south, west,
  north, east], "url", "bytes", "sha256"}]}`, addresses relative to it.
- `PretendPhone` (with `WEB`, a folder that keeps what came from the web, and `-make`) is not part of the app: it lets the watch simulator talk to this code
  (`watch/tools/phone_server.py` of the notes repository).

## Making a map of a place

`MapShelf.make(around:)`, or the watch's request `area`, makes a map of about ten miles by ten in a few seconds, on the
phone itself (`Sources/Outland/Making`). No server of ours, no account; the two services below learn which tiles are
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

**Limits of OpenFreeMap for apps** (openfreemap.org/tos, 19 December 2026), kept in `OpenSources`: at most 3000 tiles and
50 MB for one download, four at a time, each asked for by a person, with a User-Agent that names the app. So nothing here
may ever fetch a map by itself. Every map shows `OpenSources.credits`.

It throws an `AreaError` (`unreachable`, `tooLarge`, `nothingThere`, `notKept`) or, stopped, a `CancellationError`. One map
is made at a time: asking for another place stops the one before, asking for the same one joins it.

To look at a map without a watch: `echo "-make 35.33 -83.59" | WEB=/tmp/web PretendPhone FOLDER`, then
`maps/tools/draw_map.py FOLDER/*.outmap picture.png` of the notes repository.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Outland --scratch-path "$CODY_SCRATCH/o"
```

`Files/tiny.outmap` is written by the map maker of the notes repository from the made-up places in `tiny.geojson` (a copy
of `maps/tools/tiny.geojson`), so that the two sides cannot drift apart: one test reads it, another makes the same map
from the same places. Make it again when tiles change, and put its new SHA-256 into the test: `build_map_pack.py
maps/tools/tiny.geojson --bbox 45.000,10.000,45.010,10.012 --name Tiny --region Nowhere --credit Nobody --out …`
