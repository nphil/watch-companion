# WatchStore

The app's memory: one SQLite database and the watch's files, in a folder the app passes in. Swift, `WatchData`
and GRDB; builds on Linux. It knows no brand of watch: a `WatchReader` turns a piece of data into a `WatchReport`.

**One store per watch**, each in its own folder with that watch's reader. Nothing in the database says which watch
it came from.

SQLite through [GRDB](https://github.com/groue/GRDB.swift): it builds and passes its use here on Linux, and it
brings what a wrapper of our own would have to get right again (one writer with readers beside it, transactions,
migrations, cached statements). Linux needs `libsqlite3-dev`.

```swift
let store = try WatchStore(folder: folder, reader: reader)
try store.importFile(bytes, source: "128-4-1234-7", defaultUTCOffset: phoneOffset)  // then tell the watch "synced"
store.updates()                                     // an AsyncStream: something changed
try store.day(day); try store.nights(on: day); try store.latest(.heartRate)
try store.buckets(.heartRate, from: a, to: b, count: 96); try store.usualRange(.steps, before: day)
try store.activities(limit: 20); try store.recording(ofActivity: id)
try store.recovery()                                // Recovery?: measured, minutes (then), end; UTC seconds
try store.trainingLoad(weeks: 8, before: now)       // [WeekLoad]: week (its Monday), load, optimal band
try store.vo2Max(from: a, to: b)                    // [Point]: ml/kg/min
try store.readiness(); try store.loadRatio()        // every day's score; chronic load and ratio
try store.raceTimes(); try store.fitnessAge()
try store.stepStreak(through: day)                  // days in a row with the step goal reached
try store.days(from: a, through: b); try store.nights(from: a, through: b)       // spans of local days
try store.daily(.stress, from: a, through: b)       // lowest, average, highest of each day
try store.values(.steps, from: a, through: b)       // one column of the days; also `clocks`, `nightFacts`, `stageSeconds`: for years
try store.ways(); try store.way(ofActivity: id)     // lines for a map, 300 points at most, without reading a recording
try store.hasWays()                                 // whether there is any, without reading one
try store.holdings()                                // since when, how many activities, nights and days
store.bestEfforts()                             // per activity: highest point; a run's fastest mile to marathon
try store.rename(activity: id, to: name); try store.remove(activity: id)         // the person's changes; they stay
try store.importFiles(many, defaultUTCOffset: phoneOffset)                       // a history, about a hundred at a time
try await store.readAgain()                         // after an update; returns how many files it read, mostly 0
try store.add(madeHistory, utcOffset: offset)       // years of a made-up watch, written as they end up
try store.pending(.homeAssistant, limit: 500); try store.confirm(.homeAssistant, through: number)
try store.rewind(.homeAssistant, to: number)        // hand out again what changed after it
try store.fileURLs()                                // the raw files, for sharing
```

## Import

- The raw bytes are written and flushed first, then everything they say in one transaction, and only then does
  `importFile` return. An import that is cut off leaves no half state and can be repeated.
- A file is known by the key its reader gives it. The same bytes again change nothing. A longer copy that
  contains the shorter one (the reader decides that; today's monitoring file grows) takes its place; a different
  file under the same key is kept beside it. Damaged files, and files the reader does not know, are kept and
  marked.
- `importFiles` does the same for many files in one transaction, with one flush of the folder and one word to
  `updates()`: all are kept, or none when it throws. What comes out is what one after the other would give, change
  numbers included. A damaged file is kept and marked like any other and does not touch the rest.

## Reading again

- **Raise the reader's `version` when it learns or fixes something, `WatchStore.version` when the store computes
  something else from the same reports.** Opening a store never reads files again. `readAgain()` does, and does nothing
  when all are read by this version: call it after opening and whenever the app wakes.
- It works in a second database in the folder `again`, a quarter of a second at a time. The store shows all its old
  values and takes new files meanwhile. When every file is in, what came out differently moves over in one transaction,
  which is the only moment an import waits for.
- Cancelled, or with the app gone, it goes on at the next call. Another version of reader or store begins anew. If a
  kept file is missing it throws, and the old values stay.
- Only real differences are changes. A sample hour, day or night that comes out as before keeps its change number, so
  nothing is sent again; an activity its file no longer holds is removed.
- **A new table has to be named in one of the three lists on top of `Reread.swift`**: those that follow from the files
  alone need nothing else. A test fails for one that is in none.

## What is held

- Samples: one row per metric and UTC hour, six bytes a sample, with count, lowest, highest and sum for bucket
  reads. A sample is identified by metric and second.
- Day totals (steps, distance, active calories, floors, intensity minutes): the watch's running totals since
  local midnight, merged by the larger value per kind of movement, so that several files of one day count once.
  Days are the watch's local days, taken from each file's own time zone; a total stamped midnight stays in the
  day it closes. The `utcOffset` metric records the zone beside the totals.
- Day records, nights and naps (averages computed from the samples, so they fill in when the monitoring file
  comes after the sleep file; any stretch with a start and an end is a night, with or without stages or score),
  activities (the summary; the recording is read from the file when asked).
- **Ways**: the line of an activity for a map (`Way.swift`), simplified so that it stays within 2 to 8 m of the
  recording with 300 points at most. Positions no one can have reached from the ones around them are left out.
- **Removed activities**: the change number of the removal (table `gone`), so that `pending` tells each destination, which
  then finds no such activity. Apple Health deletes its workout; Home Assistant cannot (`HomeLink`).
- **Heart rate during a workout**: the average of each minute of the recording, stamped at the minute's start,
  joins the `heartRate` series unless the all-day data has a sample in that minute; all-day data that comes later
  takes its place. These samples travel by the change numbers like any other and go when their activity goes (the
  hour then says so in `removedAt`).
- **Bests** of each activity, worked out from the recording as it comes in (table `effort`): the highest point, and
  for runs the fewest seconds over a mile, 5 km, 10 km, half marathon and marathon anywhere in it, pauses counted.
  A stretch ends where the distance leaps or goes back, and what is faster than anybody runs is left out. Activities
  stored before the table came have none until their files are read again.
- **Training values**, in tables of their own, without change numbers: they go to no destination, screens hear
  of them through `updates()`.
  - `recovery()`: the newest recovery time the watch gave, also one that has ended.
  - `trainingLoad(weeks:before:)`: per local week (Monday to Sunday) the last weekly load the watch gave, with
    its optimal band; in a week without one the last acute load, without a band. The `weeks` count back from the
    week `before` lies in; weeks without data are left out.
  - `vo2Max(from:to:)`: the last value of each local day. Cycling has a value of its own, given only when the
    watch never gave another.
  - `readiness()`: one a day, oldest first: score (0 to 100), sleep score, recovery minutes, the week's HRV and
    that day's usual band. The day's last score counts; what only an earlier one of the day said is kept. Its
    recovery time also feeds `recovery()`.
  - `loadRatio()`, `raceTimes()`, `fitnessAge()`: the newest of each the watch gave.
  - `sleepNeed(from:to:)`: the last need of sleep (usual and tonight's, in minutes) the watch said in that stretch.
  - `stepStreak(through:)`: counted from the day records; a day still under way does not end the run.
- **Nights** keep the parts of the score. `nightMarks()` gives day, times and minutes asleep of every night and nap
  in one go, for calendars.
- Not stored: the other training values of the kept files (training status, endurance and hill scores,
  acclimatization, thresholds).

## Who has what

Every row carries a change number. Each destination (`homeAssistant`, later `health`) has its own position:
`pending` lists what changed after it, `confirm` moves it. A row that changes again while it is on its way has a
new number and is sent again.

## Size and speed

Measured on the shared Linux server in a release build with a sample a minute for heart rate, stress, Body
Battery and breathing: a year is about 42 MB of database and 14 MB of files.

One made-up year (913 files, a night each day, an activity every other day), with the server overloaded, so that these
are upper bounds: everything the Today screen shows 3 ms, all days 5 ms, all nights 15 ms, `daily` 5 ms, all activities
2 ms, `ways` 3 ms, `holdings` under 1 ms. Opening took 100 ms there and 4 ms on a quieter machine.

Not measured yet: the same with five years, how long importing and reading again take on a quiet machine, and anything
on an iPhone. Overloaded, 913 files took about two minutes for either, and a file that came in while they were read
again waited 0.9 s at most. To measure, with the number of years in `WATCH_STORE_YEARS`:

```sh
WATCH_STORE_YEARS=5 swift test -c release -Xswiftc -enable-testing --build-system native --package-path Packages/WatchStore --scratch-path "$CODY_SCRATCH/ws-release" --filter yearsInTheStore
```

## Test

```sh
cd iphone
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/WatchStore --scratch-path "$CODY_SCRATCH/ws"
```

The tests use `PretendData` (in `WatchData`), a made-up brand. `SpeedTests` (above) measures the store alone;
`StoreSpeedTests` needs files of real size and lives beside a brand's reader, whose README says how to run it.
