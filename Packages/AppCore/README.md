# AppCore

What the app decides, away from Apple's frameworks, so that it is tested on Linux. No brand of watch.

- `Stores`: one `WatchStore` per watch, keyed by its serial number, opened once and shared.
- `WatchStore.wish(for:)` / `keep(_:_:)`: what the watch's conversation is told about a piece; `keep` is true only
  once the piece is stored. `knownWatch` / `remember`: the watch's name, battery and last sync, kept with the data
  so that a launch without the watch can still send.
- `HomeService`: the pairing (in a `Vault`), when to send, the state screens show (`HomeState`) and what a command
  does (`CommandHands`). Cancel the task of `send` when time runs out; what did not arrive goes next time.

```sh
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/AppCore --scratch-path "$CODY_SCRATCH/ac"
```
