# Garmin

Everything that knows about Garmin watches (tried with the Instinct 3 Solar). Swift and Foundation; builds on
Linux.

- **`GarminLink`**: the Bluetooth conversation, `GarminConversation`, a `WatchConversation` of `WatchLink`:
  framing, the reliable channel, messages, control, structured exchange, file sync. No input or output, no clock.
  The channel ends the conversation after 31 seconds without a word from the watch. One that answers but misses
  packets gets them again every second, up to 30 times.
  It offers the watch's data files (kind 128/x), named `type-subtype-stamp-number.fit`, and before them what the watch
  wrote down about faults (`WatchPiece.isFault`, `.log`): 255/244 an app that ended with an error, 255/245 a forced
  restart. The watch names both kinds among those it hands out; what is in them is not known yet. It also makes the
  watch ring ("find my watch", structured exchange field 12) with a time limit, and stops it. The other way round, the
  watch's "find my phone" (message 5039, one byte: seconds) and its cancel (5040) get the plain acknowledgement and
  come out as `WatchEvent.ringPhone` and `.stopRingingPhone`; ringing is the app's job.
  - **Watch settings** (structured exchange, service 42): `SettingsPages` turns a page and its values into
    `WatchLink`'s rows and changes back into the watch's fields; `SettingsExchange` asks one question at a time (6 s
    each, after a running sync). Left out: hidden rows, rows for Android or the watch only, gaps, explanations,
    links into the maker's app or the store, row kinds it cannot draw, headings without rows, rows that would do
    nothing (no value, nothing to open), and rows to pages with nothing to set: 5 Watch Face, 13 Safety, kind 147
    ("No Settings"). The row that leads to the notifications (page 90) gets its value from page 66, which the app asks
    for with the first page: what comes through in general use, or "Off". A page is asked without
    its linked pages (depth 0), and **never** one whose lower 16 bits are 142 (it crashes the watch). Traces of
    settings and calendar messages hold byte counts only.
  - **Menus of a page** (page field 6): offered are an item that leads to a page (kind 4, link 0 or 9, not to a
    forbidden or bare page) and, on an activity's page (kinds 18 and 147), the page's own action (kind 7, no link, not
    marked destructive), sent with message 10 (page, item number) and answered by 11 (status, message, read again,
    leave). When it leaves, the loaded pages that led to it are read again. **Never offered and never sent:** sync,
    remove this device and device priority (kinds 1, 2, 8), any item whose number one of those shares, and anything on
    a page of kind 142. `SettingsPages.press` makes the only such question.
  - **Lists to put in order** (row kind 15): a move sends the item's number and its new place counted within that list
    (change field 11: 1 place), a removal field 11: 2. Removal only when the list's button says delete (3 = 1) and the
    item's field 5 does not say no. After every answer the page is read again (the order is not in the values); changes
    still waiting are shown meanwhile, and a change the watch did not take drops the moves and removals behind it.
    A list whose button says add shows no button.
  - **What can join a list** (the Controls page, 3): a bare row (kind 18, no link, no action) on a page with a list
    whose button says delete. A tap sends the bare row (message 5: page, row) and the page is read again; meanwhile the
    thing stands at the list's end. The row's number is 1000 above the item it becomes. Items (field 6) and rows
    (field 18) name their picture by number; `ControlSymbols` gives the system's symbol for each control.
  - **Calendar** (`CalendarMessage`): the watch's request and the answer, texts cut to the asked UTF-8 lengths.
  - **Notices of the app's own** (`NoticeExchange`): what iOS shows, the watch gets from iOS itself. Beside that the watch
    takes notices from a phone's app, the way it does on phones without iOS. With `LinkOptions.offersNotices` the app sets
    bit 6 of its abilities; the watch then sends message 5036 (one byte: wants them or not, its wearer's own switch, and one
    unknown), answered with 0 for "has some" or 1 and the same two bytes. A notice goes out as a headline (5033: 0 new, 1
    changed, 2 gone; flags 0x12; the category, 12 a text, 0 other; how many of it there are; its number, 32 bits; 2 = has
    actions). The watch asks for the texts it wants (5034: 0, number, then for each text its own number and, for title,
    subtitle, text and actions, the most bytes) and for the name of the source (5034: 1, identifier), or says what its wearer
    did (5034: 128, number, action; 98 = put away). Each question is acknowledged with two more bytes (0, 0) and answered in
    pieces of at most 300 bytes (5035: whole length, checksum of everything up to the end of the piece, where it starts),
    the next once the last is confirmed. The size of the text goes last, wherever the watch asks for it. **Not yet proven on
    the real watch**: whether it takes them from an iPhone, and whether those of iOS still come meanwhile.
  - Web requests of the watch's apps (service 2, field 1) come out as `WatchEvent.web` when their host is in
    `LinkOptions.webHosts`; everything else is refused as unknown. Headers and text travel as `WatchObject`, the watch
    apps' own value format. The answer goes out in pieces as large as the watch's own (its message limit minus 38
    bytes): 375 bytes each, as other messages use, would be about ten times slower. The real watch fetched 4.8 MB of
    maps this way at 7.2 KB/s (2026-12-23). Now and then an answer hangs for 3 to 8 s, also without any app running; why
    is not known yet. A piece that the watch confirms after more than 2 s leaves a line in the journal: `Slow answer:
    5.7 s, there after 5.5 s, sent again 2x`. Late there and sent again: lost on the way. There at once and confirmed
    late: the watch was busy. `others waiting`: other messages were still on their way when the confirmation came.
    `WebAnswer.packed` sends the content smaller (`Packer`: Base64 letters in six bits instead of eight, wrapped as zlib
    or gzip) with its size before packing in field 5. Which wrapper the watch reads is not known yet; whether it asks for
    packed answers at all is `WebRequest.takesPacked` (field 7).
  - The watch's **own requests** (service 2, field 5) come out as `WatchEvent.web` with `Format.raw` when
    `LinkOptions.hasInternet` is on, for the weather and satellite data on `api.gcs.garmin.com` only; its owner's
    contacts, tracking, registrations and logs stay refused. They are passed on as they are, with the watch's own
    headers, and the answer goes back unread (field 6), or as a transfer whose pieces the watch asks for (service 7).
    The journal gets the path, the names of query and headers and the sizes, never a value: they hold the position and
    the watch's sign-in. **Not yet tried on the real watch**; the layout is from community notes, only the start of a
    request was seen.
  - **Apps** (`AppsExchange`, structured exchange service 3; `FileUpload`): list, open, remove, and put one on the
    watch, one thing at a time and never beside a sync: one asked for meanwhile starts once the app was seen on the
    watch, or failed. An app travels as a file of kind 255/17: ask for a place
    (message 5005), ask where to start (5003), then pieces of 3969 bytes (5004), each with the checksum of everything
    so far. It counts as installed once the watch lists its ID with the exact size of the file, which also tells an
    update from the version before. The way of the message pieces is the one Gadgetbridge took with this watch
    (0.9 MB in 24 s, 2026-12-19), and it works from here on the real watch: the app updated Outland (24 KB,
    2026-12-23) and removed another app. A new app, a large file and an interrupted one were only tried with
    `PretendGarmin`. The watch also
    knows a second, faster way (a data channel of its own), which is not built. Hand-installed apps have version 0 in
    the list.
  - **Options of an app** (`AppsExchange` too, service 4): `tellApp` writes texts into them, `askOptions` reads the texts
    among them; the watch then sends them in a message of its own. An app that runs is told by the watch. **Not yet tried
    on the real watch** with an app installed by hand: it refused the first time (2026-12-25), while that app was itself
    asking for something. This is not the settings page of an app, which must never be asked for.
  - **News for an app** (`wakeApp`): tells an app on the watch to ask, in two ways, both **not yet tried on the real watch**.
    In the conversation: service 24, field 3 (1 a number of ours, 2 the app's ID with hyphens, 3 some JSON), answered by
    field 4 (2: 0 is fine). And over the watch's own Bluetooth service for messages to its apps, 6A4E8022, channel 1 of the
    app's `WatchKind`, which the link does without where it is missing (`AppMessenger`, one line opened for each message,
    every step answered with 0 for fine): `00 01` ID `00`; `F1 05` key `00`; `F1 00 02` size (32 bits); pieces of 19 bytes,
    each after a byte with its number in the upper half and 1 in the lower; `F1 01`, how many, checksum of all; `00 02 01`.
    The message is a `WatchObject`, one byte before it says how many zeros fill it up to whole words, scrambled with XXTEA
    and the key that went ahead.
  - `AppFile` reads the ID and kind out of an app's file, so that nothing else is ever sent.
  - `AppStore` is the maker's store asked by an app's ID, without a login, for the address of its picture.
  - **Its files** (`FileSync`): the list, then each wanted file with its running checksum. Those of the kinds that pile up
    (health, metrics, device) are marked as fetched once the app has stored them, and up to 60 stored earlier, one after
    the other; then the list is read again. The watch lists only 75 unmarked health files and hides newer ones.
  - **Routes and workouts** (`SendExchange`, the same `FileUpload`): a course file of kind 128/6 or a workout file of
    kind 128/5 (the line to change for another try), one at a time, after a sync and after an app. A refusal is told
    apart by the step: asked for a place, the start, or a piece, with the watch's number. **Not yet proven on the real
    watch.**
- **`GarminFiles`** also writes a route as a FIT course (`CourseFile`): file type 6, course with name and sport, one
  lap, timer start and stop, records with position, distance and height, waypoints near the line as course points with
  their kind (turns, water, summit; numbers from the FIT SDK's profile), a turn on the pass that follows the turn before.
  Distances are of the whole line; the line is then thinned to at most 2,000 points that stay within 3 m of it
  (more only for a line too long for that). Names are cut to 31 bytes of Latin letters.
- **`GarminFiles`** also writes and reads workouts (`WorkoutFile`): file type 5, one workout (sport, capability 32,
  number of steps, name), one message a step, a repeat after its steps naming the first. A time is in milliseconds, a
  distance in centimetres, a pace target a range of speeds in mm/s, a heart rate target a zone 1 to 5. Reading leaves
  out targets the app does not have and refuses nested repeats, other ways to end a step and more than 50 steps.
- **`GarminFiles`**: turns those FIT files into `WatchData`'s `WatchReport`. `GarminReader` is its `WatchReader`;
  raise its `version` when it learns or fixes something, so that the app reads its kept files again.
- **`PretendGarmin`**: a pretend watch for tests, which behaves as ours does in the recordings. `PretendSettings`
  serves made-up settings pages with every kind of row, menus, lists to put in order, refusals, and the page that
  crashes it; it also asks for the calendar.

```swift
let file = try GarminFile(bytes, defaultUTCOffset: phoneOffset)  // throws only if this is not a FIT file
file.kind, file.identity, file.integrity, file.days, file.report
file.monitoring, file.sleep, file.heartRateVariability, file.metrics, file.activity, file.solar, file.battery
```

- A part is nil or empty when the file says nothing about it. Damaged and cut files give what could be read;
  `integrity` says what was wrong. `FitFile` / `FitMessage` read any message by number.
- Times are `Date`, units SI. A local day is a `LocalDay`; the time zone comes from the file when it has one.
- `identity` (file id, length, checksums) is what stops a file being imported twice.
- Monitoring totals run from local midnight per kind of movement. `monitoring.increments` covers one file; for
  a day made of several files pass all their `totals` to `ActivityIncrement.between`, or counts are doubled.

## The maker's export

`GarminHistory` reads the ZIP of "Export Your Data" on the maker's account page: recordings lie in ZIPs inside it,
next to JSON files. Names and folders differ, so everything is told apart by what is in it: a ZIP is opened (three
deep), a file with `.FIT` at byte 8 is a recording (up to 64 MB), a JSON with `summarizedActivitiesExport` gives the
activities' names (`startTimeGmt` in milliseconds; a name that is just the sport's is not taken). Settings, courses and
other files that say nothing about the wearer are skipped, and a part that cannot be read loses only itself. The
export's other JSON (nights, daily figures) is not read: the recordings hold the same. A single `.fit` file or a ZIP of
them, from any source, is taken too. A ZIP packed inside the export is unpacked to a file only while 2 GB stay free
beside it; else the import stops as out of space.

## Messages

Certainty: **known** = in Garmin's published profile (FIT SDK); **likely** = community decoders
(Gadgetbridge, names only, no code) and/or agreement with real files; **unknown** = not exposed.

| No | Meaning, what is read | Certainty |
|---|---|---|
| 0 | file id: type, maker, product, serial, created, number | known |
| 12, 18, 19, 20, 216 | sport, session, lap, record, time in zone | known; session solar (204) and body battery (215, 216) likely |
| 21 | event: timer stop/start = pause | known; event 74 = sleep start/end: likely |
| 23 | device info: watch battery (index 0, field 32) | known |
| 34, 103, 162, 241, 273 | local time minus UTC; 103 also resting energy (known), step goal (likely) | known; 241 likely (its offset matches) |
| 55 | monitoring: heart rate, activity and intensity, steps/strokes, distance, calories, intensity minutes | known; climb totals (35, 36) likely. An intensity total (37, 38) may come without the other, which then stands |
| 79, 140 | VO2 max | likely (79), likely (140) |
| 104 | battery | known message; percent likely |
| 211 | resting heart rate (average, today) | likely |
| 227 | stress (field 0, known); Body Battery (field 3) | stress known, Body Battery likely |
| 229, 269, 297 | VO2 max, blood oxygen, breathing | known |
| 232, 369, 378 | training status, readiness, load | likely |
| 275, 346, 398, 412 | sleep stage, sleep score, skin temperature, nap | known; "stage time = end of stage" likely |
| 279 | altitude, every two minutes | likely (agrees with 281) |
| 281 | acclimatization, altitude | likely; unit of acclimatization and heat field unknown |
| 284 | recovery time | likely |
| 318 | solar cell reading: level, status | likely; **scale and status codes unconfirmed** (indoor values 0 to 8) |
| 339, 402, 403 | race predictions, hill score, endurance score | likely |
| 356 | thresholds (power, heart rate) | likely |
| 370, 371 | night HRV summary and values | known |
| 382 | restless moments | likely |
| 410 | sleep need | likely |

Seen in real files and **not** read:

| No | What is known | Certainty |
|---|---|---|
| 24 | 27-byte blob with a time inside, perhaps an internal log | unknown |
| 188 | probably switches the optical heart sensor on and off | likely |
| 233 | four bytes a minute; no link to heart rate, perhaps movement data | unknown |
| 355, 408, 484 | constant or slowly changing numbers | unknown |
| 410 (fields 7, 8) | look like a bedtime window in minutes | unknown |
| 545 | repeats the values of 356, perhaps a backup of them | unknown |

## Not yet checked against the watch

Sleep stages of the real watch reach the screen (2026-12-23), but were not compared with the watch's own numbers.
No HRV or activity file has been read yet.
Find my phone from the watch has not been seen in a recording: how long it asks for, and what the watch shows while
it waits, are unknown.
No route or workout has been sent to the real watch: whether it takes kinds 128/6 and 128/5 this way, lists the
course or the workout and needs anything more in the files is unknown. The journal lines "Route: …" and "Workout: …"
say which.
Settings pages of the real watch parse without unknown row kinds, and the app has changed a value on it. Untried
there: menu actions, changes of a list (the Controls page is read and understood, but nothing was added, moved or
removed on the watch; the page behind the glances' "Edit", 165, has not been read), action rows, choice
confirmations and the calendar answer. Those
parts follow the published profile and pass tests with built
files (activity also reads Garmin's SDK sample files). Confirm with real files: sleep start and end events and
stage timing, the solar scale, climb totals, the training values.

## Test

```sh
cd iphone
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Garmin --scratch-path "$CODY_SCRATCH/g"
```

- Link tests talk to `PretendGarmin` over a simulated radio; `RecordingTests` replay the recordings of the real
  watch in `captures/` of the notes repository when present, and `SettingsTests` parse its settings answers there
  (personal data: never copy it here).
- Reader tests build their own files (`Tests/GarminFilesTests/FitWriter.swift`).
- `RealFileTests` also read `captures/fit/` of the notes repository when present (personal data: never copy it
  here). `WATCH_DATA_SUMMARY=1 ... --filter summary` prints what each file holds.
- Speed: `-c release -Xswiftc -enable-testing --filter SpeedTests` (30,000 points, about 1.3 MB: under 10 ms
  on the development server).
- Speed of the store with that many days of real-sized files:
  `WATCH_STORE_SPEED=365 … -c release -Xswiftc -enable-testing --filter StoreSpeedTests`.
