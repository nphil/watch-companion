import Foundation
import Testing
import WatchData
@testable import WatchStore

@Suite struct EffortTests {
    /// A point every ten seconds; each step says how far it went.
    private func track(_ steps: [Double]) -> Track {
        var track = Track(), distance = 0.0
        for (i, step) in ([0] + steps).enumerated() {
            distance += step
            track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(i * 10)), distance: distance))
        }
        return track
    }

    @Test func theFastestMileWithinALongerRun() throws {
        // 3 m/s, then 5 m/s for 2 km, then 3 m/s again.
        let steps = Array(repeating: 30.0, count: 50) + Array(repeating: 50.0, count: 40) + Array(repeating: 30.0, count: 40)
        let best = WatchStore.fastestStretches(track(steps))
        #expect(abs(try #require(best[.mile]) - 1609.344 / 5) < 0.01)
        #expect(best[.fiveK] == nil)
    }

    @Test func aPauseCountsAsTime() throws {
        // 1 km, a minute standing, 1 km at 4 m/s.
        let steps = Array(repeating: 40.0, count: 25) + Array(repeating: 0, count: 6) + Array(repeating: 40.0, count: 25)
        let mile = try #require(WatchStore.fastestStretches(track(steps))[.mile])
        #expect(abs(mile - (1609.344 / 4 + 60)) < 0.01)
    }

    @Test func aLeapOfThePositionMakesNoRecord() {
        // 1 km, a leap of 3 km in ten seconds, 1 km: neither half is a mile.
        let steps = Array(repeating: 40.0, count: 25) + [3000] + Array(repeating: 40.0, count: 25)
        #expect(WatchStore.fastestStretches(track(steps)).isEmpty)
        // As fast as a car the whole way: not a run.
        #expect(WatchStore.fastestStretches(track(Array(repeating: 100, count: 30))).isEmpty)
    }

    @Test func aRecordingWithoutDistanceHasNone() {
        var track = Track()
        for i in 0..<100 { track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(i)), heartRate: 100)) }
        #expect(WatchStore.fastestStretches(track).isEmpty)
    }
}
