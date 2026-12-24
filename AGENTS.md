# iPhone companion for watches

A native iPhone app that replaces the watch maker's phone app, first Garmin's for the owner's Instinct 3 Solar 45 mm. Order of priorities: great design and UX, performance, reliability, a joy to use. The plan, the protocol notes and the recordings of the real watch live in the notes repository (`/data/home/garmin`, this checkout is its `iphone/` folder): start with `docs/IPHONE-APP-PLAN.md` there.

**Everything committed here can be read by anyone.** The forge repository is the source of truth and private; its copy `nphil/watch-companion` on GitHub is public since 2026-12-22, because GitHub's Macs are free for public code. The owner may close it again. So: no keys, addresses, serial numbers, recordings, health data or unreleased plans in files, commit messages, run logs or artifacts, and never a signed app as an artifact.

**All rights reserved** (`LICENSE`): never add an open-source licence, never bring in code whose licence would bind the app (GPL, AGPL, LGPL). List what comes from others in `THIRD-PARTY-NOTICES.md`. No issues, no pull requests.

## Layout

- `Config/Brand.xcconfig`: the app's name and its fixed identifiers. **Renaming the app = changing `BRAND_NAME`**, nothing else. `tools/check_brand.py` fails when the name turns up anywhere else, so use neutral names in code.
- `project.yml`: XcodeGen project; the `.xcodeproj`, `Info.plist` and entitlements are generated, never committed.
Brands of watch are kept apart. A second brand is one new package and one folder in the app; database, Home Assistant, Apple Health and screens stay as they are. `tools/check_layers.py` fails when a brand leaks out of its two folders.

Neutral, the same for every watch (no Apple framework, none may name a brand):

- `Packages/WatchLink`: how the app and a watch's conversation fit together. A conversation does no input or output and reads no clock, so every run is repeatable.
  - `LinkKeeper`: when to connect, start over and slow down. `WatchConversation`: what each brand implements. Data comes as named pieces (`WatchPiece`): the app says which it wants, and confirms each one stored.
  - The watch's own settings (`Settings.swift`): pages of rows the app can draw (switch, choice, number, time, date, height, text, action, link, list to put in order) with what a page's menu offers, changes and events. Calendar requests and events (`Calendar.swift`). Nothing about a brand's numbers or field layout crosses this line.
- `Packages/WatchData`: health and activity data as every watch delivers it (`WatchReport`), and `WatchReader`, which each brand implements to turn a piece into a report. `PretendData`: a made-up reader for tests.
- `Packages/WatchStore`: the app's memory: the pieces and everything computed from them in SQLite, what screens read, and what each destination still has to get (README). One store per watch.
- `Packages/HomeLink`: the client of the LibreWatch integration for Home Assistant: pairing, signed messages, batches, commands, actions, which kinds of data are sent (README).
- `Packages/ScreenData`: turns a `WatchStore` into what pages show (`Pages`), training included, with the arithmetic of the ring (`RingLayout`, `Glide`), the words for numbers and times (`Words`) and the made-up watch (`SampleWatch`; a build makes its data once per state and uses it again at the next start). All times are minutes on the watch's own clock, never the phone's time zone.
- `Packages/AppCore`: what the app decides, away from Apple's frameworks (README).
- `Packages/AppSources`: watch apps by link: sources, downloads, and the way of an app to the watch (README).
- `Packages/Outland`: the phone's half of Outland, the owner's map app for the watch (README): keeps maps, answers the watch.

One package per brand:

- `Packages/Garmin` (README): `GarminLink` (the conversation and its layers), `GarminFiles` (FIT files and what their messages mean, the `WatchReader`), `PretendGarmin` (the watch's side in software, for tests, screenshots and demo mode).

The app:

- `App/Link`: the thin iPhone part. A `WatchKind` is everything the app needs to know about a brand. `WatchRadio` (Core Bluetooth) finds the watch (`WatchSearch`), opens its channels, obeys `LinkKeeper` and stores what arrives on its own queue; `Awakening` has iOS start the app now and then; `Journal` is the log of what happened while nobody looked, at most 240 KB so that the report fits into a message; while a map is on its way to the watch, single messages stay out of it.
  - `LinkModel` is what screens read: the watch's name, link state, battery, sync progress and last sync, `dataVersion` (goes up when stored data changed) and `read { store in … }`, which reads off the main thread. It also rings the watch and starts a sync.
- `App/Home`: `HomeModel` is what screens read about Home Assistant: its state, the kinds sent, pair and forget. `PhoneServices.swift`: Keychain, notifications, iOS background time.
- `App/Settings`: `SettingsModel` is what screens read about the watch's settings (a `SettingsSource` answers: `LinkModel`, or `SampleSettings` with made-up pages of every kind of row).
- `App/Apps`: `AppsModel` is what the page Apps and its pages read and call: the list (`AppList` in `AppCore`: what the watch lists put together with what the sources offer, and each app's button), sources, and the maps of Outland. It runs the one `AppShop` and `MapShelf`; an `AppsLink` is the watch's side (`WatchRadio`, or a made-up one). `StorePictures` gets the pictures no source has from the brand's store (`WatchKind.appStore`, asked by app ID without a login), keeps them scaled down in Caches and asks again after a week for an ID the store does not know. `SampleApps` is the made-up data: the real shop and shelf over a made-up web and watch.
- `App/Calendar`: `PhoneCalendar`, the switch and the reading of the iPhone's calendar when the watch asks.
- `App/Health`: `HealthModel` is what the Apple Health page reads and calls: a switch per kind (all off at first), the last write, what iOS refuses; `send()` after a sync. `HealthKitWriter` turns the neutral items of `HealthService` into HealthKit objects (the capability and both usage texts are in `project.yml`).
- `App/Garmin`: the only `WatchKind` so far. `App/WatchKinds.swift` lists them all.
- `App/Screens`: the pages of the design, one folder per place. `RootView` shows the connecting page or the places (Apps only when the watch takes apps). `Book` is what every page reads from: the chosen watch, or a made-up one while someone looks around without a watch (or a picture is taken). `Kit` holds colours, type and shared pieces.
  - Today: `RingTime` is the one moving value; `RingDisc` is sixteen pieces that are drawn once and only rotated. Nothing that follows a finger may read data.
- `App/FirstContact`: the page **Test** at the end of Watch: checks on the real watch that tick themselves off, numbers, journal, report (journal and the watch's files) and licences.
- `design/`: `DESIGN.md` is the specification of every page, state and word; `mock/` is the same as a clickable iPhone (`node design/check/serve.mjs`, port 8181, `/mock/`); `check/` presses every control and checks layout, texts and motion. A screen is done when it matches the mock.
- `Resources/Fonts`: Manrope in two weights, Latin letters only. `Resources/Licences`: the texts the app shows under Licences.
- `Resources/Assets.xcassets`: `PickerWatch` comes from `design/picker/watch.svg` through `tools/make_picker_picture.py`.
- `Resources/AppIcon.icon`: the app icon in Apple's layered Icon Composer format: flat drawings in `Assets/`, colours and glass in `icon.json` (groups run front to back). iOS makes the dark, tinted and clear versions itself. The compile run saves pictures of all six as the artifact `icon`.

## How data moves

- **Watch to phone:** each piece is imported into that watch's `WatchStore` (`Application Support/watches/watch-<serial>`, readable after the first unlock, part of the iPhone's backup); the watch hears "stored" only after the import returned. The watch is not told to mark files as synced, so the maker's app still sees them.
- **Phone to Home Assistant** (`HomeService`): after every finished watch sync, when the app comes to the front, after pairing, and when Bluetooth wakes the app but at most every ten minutes. Always inside iOS background time. The first contact after pairing (`greet`) goes on trying for two minutes and shows "Connecting": the first time ever iOS asks the person about the local network just then, and refuses every connection until they have answered. A kind switched off stays on the phone and follows when switched on again.
- **Phone to Apple Health** (`HealthService`): `HealthModel.send()`, inside iOS background time. It reads what changed in the store, writes it, and only then confirms it. Every object has a sync identifier and version, so writing again replaces and never doubles; what vanished or shrank is deleted. A kind switched on later gets everything stored; switched off it stops, and Health keeps what it has. Energy score and stress do not go to Health. Writing works with the phone locked, except workouts, which wait until it is unlocked.
- **Watch settings** (`Packages/Garmin` README): a page is asked for only when someone opens it: the first one when Watch is opened (once a connection), others when their row is tapped. Read settings on the page Test is the exception: it reads the pages no screen shows yet (`WatchKind.pagesForReport`), one after the other, for Share report. One page comes with the first: the one that says which notifications come through (a row's `valuePage`), whose words stand on the Watch page. A change shows at once and takes the watch's answer; a refused or unanswered one goes back. A page's menu gives a button in the bar (a further page) or, on an activity, a red row that asks first (`SettingsMenu.swift`); a page with a list to put in order is the system's list with its handles showing (`SettingsListPage.swift`). The journal holds page and item numbers, never names. Nothing that syncs, removes the watch or ranks devices is ever offered or sent. The first page is kept with the watch's data (`SettingsMemory`), so it shows at once next time, dimmed without a connection. A page the watch never answered for, and during whose question the link dropped, is not asked again with the same watch software, and its row leaves; this holds for the first page too, else the watch could restart after every reconnect. The newest answer of each opened page is kept in `settings-answers.json` next to the journal and goes into Share report; the journal notes page numbers and sizes only.
- **Internet for the watch** (`WatchInternet`): what the watch itself wants from the web, and the brand lets through (`GarminLink` passes on weather and satellite data only), goes to its address exactly as asked and comes back unread, inside iOS background time. No cookies, no cache; the journal notes path, status and size.
- **Calendar to watch:** off until switched on (iOS then asks for the calendar). The watch asks when it wants; `PhoneCalendar` answers with the events of the asked span, cut to the asked lengths and number. Off or refused: an answer without events.
- **Pairing:** a `librewatch://pair?…` link, pasted or opened. It is kept in the Keychain (this device only).
- **Apps and maps:** `shop` and `shelf` are one per app, not per watch: `Application Support/apps` (also `watch.json`, the watch's last list, so the page is not empty while it is away) and `Application Support/maps`, which is left out of the iPhone's backup. Every app event of the radio goes to `AppShop`, one after the other. After the watch is ready the app asks for its list once a connection, and again after an install or removal. A web request of the watch is answered by `MapShelf` at once on the link's own queue (no network, no main thread, so it works when iOS woke the app). Outland is opened on the watch only as the direct result of something just tapped. Journal lines never carry a position, an address of a request or a source, or a token.
- **Commands** from Home Assistant, each done once and reported: `message` becomes a notification (iOS hands it to the watch), `find_watch` rings the watch, `sync_now` starts a sync.
- Plain `http` is allowed for IP addresses and `.local` names only (`NSAllowsLocalNetworking`).

## Work on it

- Test on Linux, each package on its own: `~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/Garmin --scratch-path $CODY_SCRATCH/g` (needs `libncurses6` and `libsqlite3-dev`; under a minute each, a first build longer). `Garmin`, `WatchStore`, `HomeLink` and `AppCore` have tests; `WatchLink` and `WatchData` are tested through them. Tests that use the real watch's recordings and files read them from `../captures/` and are skipped without it. Delete the scratch build afterwards.
- `tools/linux_check.sh` type-checks everything in `App/` without screens, against stand-ins for Apple's frameworks (90 s: it builds the neutral packages first; with `BUILD=<folder>` it keeps that build and takes seconds the next time). Run it before spending Mac minutes. Screens (files that import SwiftUI) are only checked by the Mac; the owner also has a local check for iPhone builds.
- `python3 tools/check_brand.py` and `python3 tools/check_layers.py` before every commit. The forge runs the tests and these three on every push (`.gitea/workflows/checks.yml`).
- The app itself compiles on a Mac only: `.github/workflows/compile.yml` in the GitHub copy runs on every push that touches the app. Push to both remotes (`origin` is the forge, `github` the copy).
- **Before pushing a change to screens,** build the app for iPhone once with the owner's local check: `tools/linux_check.sh` does not compile the screens, and GitHub's Macs can take over an hour to come.
- **Pictures of the pages:** `.github/workflows/screens.yml` (GitHub copy: a push to the branch `screens`, or started by hand) builds for the simulator and runs `tools/pictures.py`, one picture per line of `tools/pictures.txt`. Started by hand, `only` takes some: `apps` means every picture whose name is `apps` or starts with `apps-`. A picture is taken when the app says its page stands still: started with `-sample`, a debug build writes `settled` into its temporary folder (`Show.settled`). So **every page that `-page` can ask for says so** once it has what it shows (`.settles("name", when: …)`), and a line that reports "no signal" points to a page that does not.
- **TestFlight uploads need no OK** (the owner, 2026-12-23): upload what passed the checks, then tell him what changed. A release in the App Store still needs his OK. Start `testflight.yml` with `upload` set to true. Then start `app_store.yml`: the owner can install the build once its line says `VALID IN_BETA_TESTING`. A job that finds no free Mac fails after about 15 minutes with "not acquired by Runner"; start it again. It is signed by hand (`tools/signing.py`: abilities of the app ID, a store profile, the export options), because Xcode's automatic signing makes a new development certificate on every fresh Mac until Apple refuses; an ability the app newly uses goes into its `ABILITIES` as well as into `project.yml`. Try signing without a Mac: `app_store.yml` with `signing`.

## Add another brand of watch

1. `Packages/<Brand>`: its `WatchConversation` (how it talks) and its `WatchReader` (how its data is read).
2. `App/<Brand>/`: its `WatchKind`, with the watches it covers, Bluetooth channels, conversation and reader; add it to `App/WatchKinds.swift`.
3. `project.yml`: the package.
4. Tests in the package that replay recordings of the real watch, and a pretend watch.
5. `tools/linux_check.sh` and `.gitea/workflows/checks.yml`: its modules and tests.

The neutral interfaces hold only what Garmin needs today; they grow when the second brand shows what it needs. So far the screens offer the first kind only: a choice of brand comes with the second one. Known next additions: a secret that watch and app agree once and keep across restarts (one per watch, in the Keychain), and data that comes as answers to questions rather than as files (this fits named pieces as they are).

## Rules

- **Clean room.** Gadgetbridge is AGPL: never copy or translate its code. Our notes and recordings are the specification.
- **No AccessorySetupKit** (tried on the owner's iPhone, 2026-12-23): iOS itself stays connected to a paired watch, the watch then broadcasts nothing, and Apple's picker shows only what broadcasts. Declaring it in `Info.plist` also takes ordinary Bluetooth away until something was picked, so both cannot be in one app. The app asks for Bluetooth instead and takes the watch iOS holds (`retrieveConnectedPeripherals`). The price: from iOS 26 on, iOS no longer restarts such an app after airplane mode if it was not in memory; `Awakening` makes up for that within the hours iOS allows.
- iOS may list a held watch only under services it has seen itself, so a kind names some standard ones too (`commonServices`), read from a recording of the real watch.
- iOS may suspend the app at any moment: never rely on a timer to reconnect. `LinkKeeper` hands the delay to iOS with the connection request. A request with a delay carries nothing else, neither iOS's own reconnecting nor notification sharing: iOS refuses both combinations at once (`CBError` 1), which made the app ask hundreds of times a second (2026-12-23). After a refusal `LinkKeeper` waits itself and asks without options.
- **Never ask the watch for an installed app's own settings page** (page numbers whose lower 16 bits are 142). For an app installed by hand, not from the store, the watch crashes and restarts (twice, 2026-12-23). Ask only for a page a row leads to, when someone opens it, or for the `valuePage` of a row. Reading can do harm too. `SettingsExchange` refuses to make such a question and `SettingsPages` leaves such rows out; tests pin both.
- Mark a file as synced on the watch only after it is stored and its checksum matches.
- Recordings and journals hold serial numbers and personal data: never commit them.
- Never touch the watch's firmware.
- Docs change in the same commit as the code.
