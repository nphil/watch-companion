# AppSources

Watch apps by link: sources (lists of apps at an address), and the way of an app from there to the watch. Swift,
Foundation and Apple's CryptoKit (swift-crypto on Linux); names no brand of watch.

```swift
let shop = try AppShop(folder: folder, hands: radio) { bytes in AppFile(bytes).map { ($0.id, $0.kind) } }  // one per app
try await shop.add("git.example/me/apps/list.json"); await shop.refresh(); await shop.sources
await shop.updates(for: watchApps.apps, on: identity.productNumber)      // newer versions of what is on the watch
await shop.get(app, for: product); await shop.cancel(id)
await shop.progress[id]    // .moving(share), .waitingForWatch, .installed, .failed(why): the button is its own progress
for await _ in await shop.changes() { … }                                // read again
```

**Wiring it up:** give it `AppHands` (`keeper.install`, `keeper.cancelInstall`), pass on every `WatchEvent.apps` with
`heard`, and call `watchIsReady` after `WatchEvent.ready`. Then an app that could not go goes by itself later, also
after the phone's app was closed. After `ready` and after each change ask the watch for its list (`keeper.askApps`).

- A download counts only with the right SHA-256, and goes to the watch only when the file itself says it is the app
  that was asked for.
- Which version is on the watch: an app installed by hand has no version there, but the watch lists the exact size of
  its file, and that is compared with the files on offer. A size nobody offers (put there by other means) shows as an
  update. So two versions of an app must not have the same size: the tool that writes the list refuses that.
- The bar counts the download as its first fifth: Bluetooth is the slow part. It never runs backwards.

## A source

A JSON file anywhere on the web. A link to the page of a repository works too, when `list.json` is on top of its main
branch (GitHub, Gitea, Forgejo), and so does one to a folder that shows a page. Addresses may be relative to the list. `watch/tools/make_source.py` of the notes repository
writes it from the owner's own apps.

```json
{"format": 1, "name": "My apps", "icon": "icon.png", "apps": [
  {"id": "4f1d2c8a9b7e4e0d8a6c3b5f2e1d0c9b", "kind": "app", "name": "Outland", "maker": "Me", "about": "Two lines.",
   "icon": "outland/icon.png", "pictures": ["outland/1.png"], "feature": "outland", "maps": "maps/list.json",
   "versions": [
     {"version": "0.3", "date": "2026-12-23", "notes": "What is new.", "files": [
       {"watches": [4585], "url": "outland/0.3-4585.prg", "bytes": 23388, "sha256": "…"}]}]}]}
```

`kind`: `app`, `face`, `field`, `widget`, `audio`. `watches`: the makers' product numbers the file was built for.
`feature` names a part of the phone's app that works with it (`outland`, `faces`), `maps` its list of maps
(`Packages/Outland`), `faces` its list of watch face designs (`Packages/Faces`). The newest version comes first. Entries that make no sense are left out.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/AppSources --scratch-path "$CODY_SCRATCH/as"
```
