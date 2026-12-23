import Testing
@testable import ScreenData

struct ClicksTests {
    /// Moves at a steady speed (minutes a second), one touch for every picture of a 120 Hz screen.
    private func run(_ clicks: inout Clicks, from: Double, to: Double, speed: Double,
                     within range: ClosedRange<Double> = 0...100_000, start: Double = 0) -> [(time: Double, click: Click)] {
        var out: [(Double, Click)] = [], now = from, time = start
        while now != to {
            let next = to > from ? min(now + speed / 120, to) : max(now - speed / 120, to)
            time += 1 / 120
            if let click = clicks.move(from: now, to: next, within: range, at: time) { out.append((time, click)) }
            now = next
        }
        return out
    }

    @Test(arguments: [1.0, -1]) func everyBarClicksAndEveryHourHarder(way: Double) {
        var clicks = Clicks.ring
        let felt = run(&clicks, from: 5000 - way * 65, to: 5000 + way * 65, speed: 100).map(\.click)
        #expect(felt.count == 13)
        #expect(felt.filter { $0 == .mark }.count == 2, "4980 and 5040")
    }

    /// However fast it goes, single clicks stay single.
    @Test(arguments: [50.0, 240, 700, 1500, 4000]) func neverRunsIntoABuzz(speed: Double) {
        var clicks = Clicks.ring
        _ = run(&clicks, from: 0, to: speed / 4, speed: speed)  // up to speed
        let felt = run(&clicks, from: speed / 4, to: speed * 2.25, speed: speed, start: 0.25)
        #expect((8...50).contains(felt.count), "\(felt.count) in two seconds")
        #expect(zip(felt, felt.dropFirst()).allSatisfy { $1.time - $0.time > 0.03 })
    }

    /// Running out after a flick, it comes back to every bar.
    @Test func slowingDownBringsTheBarsBack() {
        var clicks = Clicks.ring
        _ = run(&clicks, from: 0, to: 3000, speed: 3000)
        #expect(run(&clicks, from: 3000, to: 3100, speed: 60, start: 1).count >= 9)
    }

    @Test func aTremblingFingerClicksOnce() {
        var clicks = Clicks.ring, felt = 0, now = 5001.0
        for i in 0..<200 {
            let next = 5000 + (i.isMultiple(of: 2) ? -0.8 : 0.8)
            if clicks.move(from: now, to: next, within: 0...10_000, at: Double(i) / 120) != nil { felt += 1 }
            now = next
        }
        #expect(felt == 1)
        #expect(clicks.move(from: 5000.8, to: 5004, within: 0...10_000, at: 3) == nil)
        #expect(clicks.move(from: 5004, to: 4999, within: 0...10_000, at: 4) != nil, "left and back again")
    }

    @Test func anEndStopsOnce() {
        var clicks = Clicks.ring
        let felt = run(&clicks, from: 4960, to: 5000, speed: 60, within: 0...5000)
        #expect(felt.filter { $0.click == .end }.count == 1 && felt.last?.click == .end)
        #expect(clicks.move(from: 5000, to: 5030, within: 0...5000, at: 9) == nil, "pulled past it")
        #expect(clicks.move(from: 5030, to: 5000, within: 0...5000, at: 9.1) == nil, "and back")
        #expect(run(&clicks, from: 40, to: 0, speed: 60, start: 10).last?.click == .end)
    }

    @Test func aNightHasStepsOnly() {
        var clicks = Clicks.night
        let felt = run(&clicks, from: 100, to: 161, speed: 60).map(\.click)
        #expect(felt.count == 12 && !felt.contains(.mark))
    }
}
