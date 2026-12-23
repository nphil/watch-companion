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
- `recompute()` derives everything again from the kept files and counts only real differences as changes. It runs
  by itself when a file was read by an older reader or store: **raise the reader's `version` when it learns or
  fixes something, `WatchStore.version` when the store computes something else from the same reports.**

## What is held

- Samples: one row per metric and UTC hour, six bytes a sample, with count, lowest, highest and sum for bucket
  reads. A sample is identified by metric and second.
- Day totals (steps, distance, active calories, floors, intensity minutes): the watch's running totals since
  local midnight, merged by the larger value per kind of movement, so that several files of one day count once.
  Days are the watch's local days, taken from each file's own time zone; a total stamped midnight stays in the
  day it closes. The `utcOffset` metric records the zone beside the totals.
- Day records, nights and naps (averages computed from the samples, so they fill in when the monitoring file
  comes after the sleep file), activities (the summary; the recording is read from the file when asked).
- Not stored yet, but in the kept files: training values (VO2 max, readiness, load), heart rate recorded during
  activities as minute samples.

## Who has what

Every row carries a change number. Each destination (`homeAssistant`, later `health`) has its own position:
`pending` lists what changed after it, `confirm` moves it. A row that changes again while it is on its way has a
new number and is sent again.

## Size and speed

Measured on the shared Linux server in a release build with a sample a minute for heart rate, stress, Body
Battery and breathing: a year is about 42 MB of database and 14 MB of files. Everything the Today screen shows
takes 4 ms (opening 4 ms), importing a day 25 to 45 ms depending on how busy the machine is, the same with a
month or a year stored.

## Test

```sh
cd iphone
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/WatchStore --scratch-path "$CODY_SCRATCH/ws"
```

The tests use `PretendData` (in `WatchData`), a made-up brand. The speed test, `StoreSpeedTests`, needs files of
real size and lives beside a brand's reader, whose README says how to run it.
