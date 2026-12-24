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
- The watch gives an app 10 MB. The shelf plans at most 9: map by map in the order they were added, whole zoom levels
  from far to near. What does not fit comes piece by piece when the watch needs it, with the phone in a pocket and no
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
- `PretendPhone` is not part of the app: it lets the watch simulator talk to this code
  (`watch/tools/phone_server.py` of the notes repository).

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Outland --scratch-path "$CODY_SCRATCH/o"
```

`Files/tiny.outmap` is written by the map maker of the notes repository from made-up places, so that the two sides
cannot drift apart. Make it again when tiles change, and put its new SHA-256 into the test: `build_map_pack.py
maps/tools/tiny.geojson --bbox 45.000,10.000,45.010,10.012 --name Tiny --region Nowhere --credit Nobody --out …`
