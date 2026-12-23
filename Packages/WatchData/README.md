# WatchData

What any watch can say, as Swift values: `WatchReport` (all-day data, sleep, HRV, training values, activity, solar
and battery readings; a part is nil or empty when a piece says nothing about it) and `WatchReader`, which each
brand implements to turn the bytes of a piece into a report. Times are `Date`, units SI, a local day is a
`LocalDay`. Totals run from local midnight per kind of movement; `ActivityIncrement.between` turns them into
amounts. No brand appears here.

`PretendData` is a made-up brand that reads lines of text, for tests of what comes after reading (`WatchStore`,
`HomeLink`). The tests of the real readers are in their brand's package.
