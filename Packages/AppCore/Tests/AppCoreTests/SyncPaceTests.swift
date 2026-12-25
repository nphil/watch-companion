import AppCore
import Foundation
import Testing

struct SyncPaceTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A night on the wrist: the watch wakes the app every five minutes, for weather and the like.
    @Test func readsAQuietWatchOnceAnHour() {
        var pace = SyncPace(), last = start, syncs = 0
        for minute in stride(from: 5.0, through: 8 * 60, by: 5) {
            let now = start + minute * 60
            if pace.isDue(last: last, now: now) { (last, syncs) = (now, syncs + 1) }
        }
        #expect(syncs == 8)
    }

    @Test func triesAFailedOneAgainAfterAWhile() {
        var pace = SyncPace(), tries = 0
        for minute in 60..<180 where pace.isDue(last: start, now: start + Double(minute) * 60) { tries += 1 }
        #expect(tries == 8)
    }

    @Test func startsWithAWatchNeverRead() {
        var pace = SyncPace()
        let answers = [0.0, 60].map { pace.isDue(last: nil, now: start + $0) }
        #expect(answers == [true, false])
    }

    /// Coming and going for an hour, every two minutes.
    @Test func doesNotStartOverAfterEveryShortGap() {
        var last = start, syncs = 0
        for minute in stride(from: 2.0, through: 60, by: 2) where SyncPace.isDue(afterGap: last, now: start + minute * 60) {
            (last, syncs) = (start + minute * 60, syncs + 1)
        }
        #expect(syncs == 6)
        #expect(SyncPace.isDue(afterGap: nil, now: start) && SyncPace.isDue(afterGap: start, now: start - 60))
    }

    @Test func aClockSetBackDoesNotStopIt() {
        var pace = SyncPace()
        let isDue = pace.isDue(last: start, now: start - 86400)
        #expect(isDue)
    }
}
