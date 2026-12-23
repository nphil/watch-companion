# iPhone companion for Garmin watches

A native iPhone app that replaces Garmin's phone app for the owner's Instinct 3 Solar 45 mm. Order of priorities: great design and UX, performance, reliability, a joy to use. The plan, the protocol notes and the recordings of the real watch live in the notes repository (`/data/home/garmin`, this checkout is its `iphone/` folder): start with `docs/IPHONE-APP-PLAN.md` there.

**Private.** This repository is the source of truth and lives on the forge only. Its GitHub copy is private too and exists only to build on a Mac: no issues, no pull requests, never public.

## Layout

- `Config/Brand.xcconfig`: the app's name and its fixed identifiers. **Renaming the app = changing `BRAND_NAME`**, nothing else. `tools/check_brand.py` fails when the name turns up anywhere else, so use neutral names in code.
- `project.yml`: XcodeGen project; the `.xcodeproj`, `Info.plist` and entitlements are generated, never committed.
- `Packages/WatchLink`: everything about talking to the watch, without any Apple framework. It does no input or output and reads no clock, so every run is repeatable.
  - `LinkKeeper`: when to connect, start over and slow down. `WatchConnection`: one conversation (introduction, time, battery, answers). `FileSync`: fetches the watch's files one by one, goes on in the middle after a lost link, marks a file as synced only after the app confirmed it is stored. `ReliableChannel`, `Framing`, `Message`, `LinkControl`, `StructuredExchange`, `Fields`: the layers below.
  - `PretendWatch`: the watch's side in software, for tests, screenshots and demo mode.
- `Packages/WatchData`: turns the watch's files into health and activity data (its README lists what each message means and how certain that is).
- `App/Link`: the thin iPhone part. `WatchRadio` (Core Bluetooth) obeys `LinkKeeper`; `WatchPicker` is Apple's accessory picker; `FileShelf` keeps the watch's files as they came; `LinkModel` is what screens read; `Journal` is the log of what happened while nobody looked.
- `App/FirstContact`: the screen of the first test build with checks that tick themselves off. It goes away when the real screens come.
- `design/`: owned by the design lead: icon, clickable mock-ups, `DESIGN.md`.
- `Resources/Assets.xcassets`: `PickerWatch` comes from `design/picker/watch.svg` through `tools/make_picker_picture.py`.
- `Resources/AppIcon.icon`: the app icon in Apple's layered Icon Composer format: flat drawings in `Assets/`, colours and glass in `icon.json` (groups run front to back). iOS makes the dark, tinted and clear versions itself. The compile run saves pictures of all six as the artifact `icon`.

## Work on it

- Test on Linux, each package on its own: `~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/WatchLink --scratch-path $CODY_SCRATCH/wl` (needs `libncurses6`; under a minute). Tests that use the real watch's recordings and files read them from `../captures/` and are skipped without it. Delete the scratch build afterwards.
- `tools/linux_check.sh` type-checks everything in `App/` without screens, against stand-ins for Apple's frameworks (15 s). Run it before spending Mac minutes.
- `python3 tools/check_brand.py` before every commit. The forge runs both on every push (`.gitea/workflows/checks.yml`).
- The app itself compiles on a Mac only: `.github/workflows/compile.yml` in the GitHub copy, started by hand because Mac minutes cost money (about $0.50 a run beyond the free ones; the owner set a limit of $10 a month). Collect changes, then build once.
- **Every TestFlight upload needs the owner's OK.**

## Rules

- **Clean room.** Gadgetbridge is AGPL: never copy or translate its code. Our notes and recordings are the specification.
- The watch is chosen through AccessorySetupKit: only then does iOS 26 and later restart the app after airplane mode. `Info.plist` must list every company ID a picker filter uses, as four hex digits, or iOS stops the app. Create `CBCentralManager` only once a watch was chosen.
- Removing the watch from this app through iOS also deletes the iPhone's pairing, which Garmin's app shares. Say so wherever that is offered.
- iOS may suspend the app at any moment: never rely on a timer to reconnect. `LinkKeeper` hands the delay to iOS with the connection request.
- Mark a file as synced on the watch only after it is stored and its checksum matches.
- Recordings and journals hold serial numbers and personal data: never commit them.
- Never touch the watch's firmware.
- Docs change in the same commit as the code.
