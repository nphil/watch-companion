# AppCore

What the app decides, away from Apple's frameworks, so that it is tested on Linux. No brand of watch.

- `Stores`: one `WatchStore` per watch, keyed by its serial number, opened once and shared.
- `WatchStore.wish(for:)` / `keep(_:_:)`: what the watch's conversation is told about a piece; `keep` is true only
  once the piece is stored. `knownWatch` / `remember`: the watch's name, battery and last sync, kept with the data
  so that a launch without the watch can still send.
- `HistoryImport`: a person's past from a maker's export (a `HistoryReader`, `WatchData`) into the watch's store, newest
  first, and all recordings out again as one ZIP. Files go in 50 at a time (or 8 MB), so memory stays level however
  large the export is. Only recordings that say something are kept (`HistoryReader.holds`); a name the export has for
  an activity is given to the one that began within two seconds, unless it was already given another name here; the
  names come last, in the last bit of the progress. Cancelling leaves
  the store whole, and the same file again only adds what is missing. Temporary files live in the `scratch` folder
  it is given and are removed however it ends.
- `SyncPace`: when to read a watch that keeps quiet about new data: once an hour, while it has the app awake anyway.
- `WatchFaults`: what the watch wrote down about apps that crashed on it and forced restarts, kept as files for the report,
  its words for the journal. A report is asked for twice at most, should asking be what breaks the link.
- `SettingsMemory` (kept with the watch's data): the first page of the watch's settings as last read, and the pages
  the link was lost over before they were ever read, per watch software, which are not asked again. `SettingsAnswers`: the newest answer of
  each opened page in `settings-answers.json`, for Share report.
- `AppList`: the page Apps: what the watch lists put together with what the sources offer, and what each app's one
  button says.
- `RouteReader`: a route file of any service or app as a `Route`: GPX, TCX, KML, KMZ or GeoJSON, told apart by what is
  in it, never by its name. FIT is a brand's format and not part of it. Nil for anything broken, cut off or without a
  line of two points; files over 60 MB, a KMZ that unpacks to more, more than 500,000 points or XML with a document
  type give nil too.
  - A file may hold several lines (tracks, courses, placemarks, features). They are taken in the file's order, and one
    that goes on within 200 m of where the one before ends is joined to it, turned round if that is the end that fits:
    exports made from map data keep the order of their pieces, not their direction. A line that is there twice counts
    once. Of what is left after joining, the longest wins: lines far apart are other ways, not stages of one. The
    segments of one track (the tracks of a TCX course or of a `gx:MultiTrack`) are always joined as they are.
  - The name is the chosen line's. Joined lines of different names (stages, streets) take the file's, else the first.
    Without any it is empty, and the caller puts the file's name there.
  - Marked places get a kind from a point type or symbol, else from English cue words ("Turn left onto …"). Their name
    is the text that says most: the street or place rather than "Left".
  - TCX takes courses, else activities. KML takes outlines of areas only when there is no other line. In KML and GeoJSON
    a line whose heights are all 0 has none: that is how "unknown" is written.
- `GPX`: a GPX file as a `Route`: its tracks (all segments), else its planned routes; waypoints and heights where given.
  Beside a track, planned route points that say a turn are turn hints. Several tracks are chosen from as above. Nil for
  anything broken or without a line. `GPX.data(of:creator:)` writes a route as such a file.
- `Shelf`: the routes or the workouts kept on the iPhone, which are waiting to go to the watch and which watch has
  them. A route (`SavedRoute`) has its whole line in a file of its own, and the watch's own file it came in; a workout
  (`SavedWorkout`) is whole in the list.
- `Forecast`: the weather of the next days at a place, hour by hour, with the service's warnings; `USWeather` gets it from
  the U.S. National Weather Service (nil for a place abroad), asks again after half an hour and keeps it on disk for half
  a day without a connection. `WalkDay`: a walk of a certain length on one of those days: what one gets when setting off
  at a time, and the best time to do so.
- `WorkoutOutline`: a workout's steps and repeats as one list of rows, the way they are moved, added and removed.
- `TrailWish`: what somebody wants to walk, read from their own words: length or time, loops, how hard, not walked yet, dirt
  roads, and where. Rules, no language model: a misread number sends people on the wrong trail. Words that ask for nothing
  are a place's name (nil).
- `Notices/`: which of the iPhone's notifications go on to the watch. `NoticeBoard` holds the person's rules (kinds, apps,
  while the iPhone is in use), decides about each `PhoneNotice` and remembers the last two days and what the person put
  right; the same words within a minute are one, and somebody who writes several times in a row keeps one place on the
  watch. `NoticeSorter` knows the plain cases (codes, messengers that name a person, apps that send one kind only) and
  guesses the rest where no language model can be asked. `NoticePrompt` is the question to the model and reads its answer.
- `PhoneRing`: what stands beside the tone when the watch looks for the iPhone (alarm or notification), how long it rings,
  and when the person is asked to allow alarms.
- `HomeService`: the pairing (in a `Vault`), when to send, the state screens show (`HomeState`) and what a command
  does (`CommandHands`). Cancel the task of `send` when time runs out; what did not arrive goes next time.
- `HealthService`: which kinds (`HealthKind`) are switched on and what Apple Health lacks, as neutral `HealthItem`s
  for a `HealthWriting` (the app's HealthKit writer, a fake one in tests). `HealthPlan` makes the items:
  - every item has an ID that is the same however often it is computed, and a version from the store's change
    number; what was written of a day, night or workout is kept in the store, so what no longer holds is deleted;
  - heart rate, breathing and blood oxygen go reading by reading; a removed reading rewrites its whole hour;
  - steps, floors, distance and active energy are the increments of the day's running total in quarter hours of the
    watch's local day; resting energy is spread evenly over the part of the day that passed;
  - a workout carries its own distance, active energy (calories minus resting), heart rate and route, and the
    day's quarter hours give that distance and energy up; one renamed is written anew, one removed in the app is deleted
    and the day gets both back;
  - each kind has its own position in the store's changes (`health.at`), so a kind switched on or allowed later
    gets everything, in batches of a few hundred things; a run cut off goes on next time.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/AppCore --scratch-path "$CODY_SCRATCH/ac"
```
