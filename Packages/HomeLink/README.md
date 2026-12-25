# HomeLink

The line to Home Assistant: the client of the LibreWatch integration (its `docs/PROTOCOL.md` is the contract).
Swift and `WatchStore`; CryptoKit on Apple, swift-crypto on Linux. It knows no brand of watch: `Device` says who
made the one it speaks for.

```swift
let pairing = try Pairing(link: scannedText)          // keep it; `key` belongs in the Keychain, never in a log
let link = try HomeLink(store: store, pairing: pairing)   // one per app
try await link.choose([.heart, .sleep])                  // the rest stays on the phone; all of them by default

let verdict = try await link.sync(device: device, watchSynced: time, over: URLSessionTransport())
for command in verdict.commands { /* do it */ try await link.finished(command.id, .done) }
let items = try await link.actions(over: transport)
let values = try await link.values(over: transport)      // for the watch face
let result = try await link.run(item.id, command: "toggle", confirmed: true, over: transport)
```

## How it works

- A reply counts only when it is a signed 200 whose `reply_to` is the message's signature. Anything else is
  `noAnswer`, and nothing is marked as sent.
- `delivered` moves the store's Home Assistant position. `later` and `noAnswer`: send again. `refused`: see
  `Outcome` for what the user or the app must do. `too_large` halves the batch size and goes on.
- The first message, and any after the watch's name, firmware or capabilities change, is `hello`. While Home
  Assistant still shows the pairing code, `hello` gets `ok` and data gets `setupPending`: submit there, then sync.
- A batch is about 500 kB, built from the oldest changes. Its `batch_id` comes from its content and the last
  change number, so an unanswered batch built again is recognised.
- Hours older than 13 days, and hours that lost a sample, travel inside `replace_range` with everything the store
  holds of the named metrics in that range. A range covers only hours that are in the batch, because Home Assistant
  deletes what it covers and may know more than a new phone does. Data older than 399 days is not sent.
- A command is recorded before the app gets it and never handed out twice, also across restarts. One that was
  not reported when the app went away is reported as failed ("interrupted").
- `choose` says which kinds (`DataKind`) go there. What is left out counts as sent; a kind switched on again moves
  the position back to where it was switched off, so it arrives after all (the rest of that stretch is sent again,
  which Home Assistant takes as the same).
- Actions are never queued: they are sent at once or reported as not run.
- `values` asks while the watch waits: two seconds per address. It saves nothing and takes no command. A LibreWatch
  from before 0.2.0 rejects the question, which means there are none.
- An `https` address is tried first, then the other; between two alike the one that answered last. A plain `http`
  address can be a stranger's machine on another network: before anything personal goes there it must answer an
  empty question with Home Assistant's signature, once a minute at most.
- A new pairing link makes everything in the store pending again.

## Limits

- Home Assistant cannot take back a night, a nap or an activity it has, so a nap deleted on the watch and an activity
  removed in the app stay there. A new name of an activity arrives.

## Test

```sh
cd iphone
~/toolchains/swift/usr/bin/swift test --build-system native --package-path Packages/HomeLink --scratch-path "$CODY_SCRATCH/hl"
```

`Tests/HomeLinkTests/contract/` is a copy of the integration's test vectors. After the contract changes, refresh
it from a checkout of the integration:

```sh
rm -rf Packages/HomeLink/Tests/HomeLinkTests/contract
cp -r ../../librewatch/tests/contract Packages/HomeLink/Tests/HomeLinkTests/contract
```

To try it against a real Home Assistant, use a throwaway one bound to 127.0.0.1 with the integration, never a
live one.
