# Faces

The phone's half of the watch faces: which designs there are, what a person chose for each, and the bytes the watch draws
from. Swift and Foundation; builds on Linux; names no brand of watch.

What a design is and what goes over to the watch is described in `watch/face/FORMAT.md` of the notes repository. **Change
it there first**, then here and in the watch app.

```swift
let shelf = FaceShelf(folder: folder, builtIn: list)      // one per app; `list` is Resources/Faces/list.json
try await shelf.load(from: app.faces, over: web)          // OfferedApp.faces of AppSources; kept, replaces the built-in ones
shelf.designs                                             // [FaceDesign], without those the watch's app is too old for
shelf.choices(for: design); shelf.set("moon", in: "window", of: "opera"); shelf.set(isBlack: false, of: "opera")
FaceShelf.values(of: slot); FaceValue.title("moon")       // what can stand there, and what it is called
shelf.set(is12Hour: true, missing: ["event"])             // the iPhone's clock, and what the phone cannot give now
shelf.faces(for: "mountains, sunset, white", home: values)  // [WishedFace]: designs that fit, filled in; empty: nothing understood
shelf.take(face)                                          // fills that design in
shelf.use("opera"); shelf.status                          // waiting, onWatch, refused; what the watch shows; when it asked
shelf.set(FaceValue.home(id), in: "left", of: "deco")     // a value of the home, kept by its ID
shelf.holdsHome                                           // the watch's face shows one: ask the home first
shelf.answer(request, values: FaceValues(event: next, home: values))    // the watch's question
await shelf.handOver(to: hands, app: id, values: values) { share in … }   // at once: shown, kept or refused
for await _ in shelf.events() { … }                       // read again
```

**Wiring it up:** put `FaceShelf.host` into `LinkOptions.webHosts` and answer each `WatchEvent.web(request)` for it. The
watch asks about every five minutes, only while it shows this watch face, and names the design it shows with its number.

**At once:** `handOver` writes the same answer into the options of the watch face (`FaceHands`, the link's part) and then
reads there which design it shows. `kept`: the watch has it, but its owner has to look at it or pick the watch face first;
`look` finds out later. `refused`: not this way, it goes with the next question.

- **In one's own words:** `FaceWish` knows the words for values, places, looks and grounds (`table`), each design's name and
  group, and what a design draws. A new design is found by those; give it a word of its own in `table` when it has a look
  of its own.
- The number in a design's bytes is the phone's own (2 to 255): every change of a choice gives a new one, so "on the
  watch" is exactly what the watch repeats. Until a design has come the watch shows the plain time and repeats nothing.
- A design sent several times without the watch taking it counts as refused, and is not sent again until it is chosen anew.
- One that would hold the watch up is `tooSlow`: the watch times every drawing and says so (`slow`, `bad` in its question; over a second it shows the plain time instead). It is not sent again either, and gets a new number when it is chosen anew.
- A value of the home can stand where a design lists `home1` … `home8`. The choice is `home:<ID>`;
  `FaceChoices.numbered` gives the chosen IDs the watch's words in the order of the slots, for the bytes and for the
  pictures alike. A value that is not offered any more shows `--`.
- `FaceBytes` writes the same bytes as `tools/face.mjs`: `Tests/FacesTests/Files/bytes.json` has every design with
  several choices.
- `FaceData` is what a picture shows, in the picture engine's words, with a likely value for all the phone does not know.

`Resources/Faces` (engine, fonts, designs), the font's licence and the test file come from the notes repository and are
never edited here: `node watch/face/tools/face.mjs app <this checkout>` writes them all.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Faces --scratch-path "$CODY_SCRATCH/f"
```
