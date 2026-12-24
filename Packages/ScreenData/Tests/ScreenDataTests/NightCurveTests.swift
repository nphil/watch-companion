import Testing
@testable import ScreenData

private func night(_ parts: [(SleepStage, Double)], from start: Double = 1000) -> NightOfDay.Slept {
    var stages: [Stretch<SleepStage>] = [], now = start
    for (stage, length) in parts {
        stages.append(Stretch(stage, now, now + length))
        now += length
    }
    let asleep = parts.reduce(0) { $1.0 == .awake ? $0 : $0 + $1.1 }
    return NightOfDay.Slept(start: start, end: now, stages: stages, asleep: asleep, score: nil)
}

private let usual: [(SleepStage, Double)] = [
    (.light, 20), (.deep, 34), (.light, 30), (.dreaming, 14), (.awake, 3), (.light, 28), (.deep, 26), (.light, 32),
    (.dreaming, 22), (.awake, 9), (.light, 40), (.deep, 6), (.light, 35), (.dreaming, 35), (.awake, 2), (.light, 24),
]
private let threeHours: [(SleepStage, Double)] = [
    (.light, 7), (.deep, 24), (.light, 9), (.deep, 18), (.light, 22), (.awake, 3), (.light, 14), (.deep, 11), (.light, 26),
    (.dreaming, 16), (.light, 30),
]
private let elevenHours = usual + [(.awake, 14)] + usual

struct NightCurveTests {
    private func curve(_ night: NightOfDay.Slept, width: Double = 360) -> NightCurve {
        NightCurve(night, width: width, softness: 9.5)
    }

    private func depth(_ curve: NightCurve, _ minute: Double, in night: NightOfDay.Slept) -> Double {
        curve.depth(at: (minute - night.start) / (night.end - night.start))
    }

    /// Nowhere is the line deeper than the deepest or higher than the highest of the stages within reach.
    @Test(arguments: [usual, threeHours, elevenHours], [120.0, 334, 361, 398])
    func neverLooksDeeperOrHigherThanItsStages(parts: [(SleepStage, Double)], width: Double) {
        let night = night(parts), curve = curve(night, width: width)
        #expect(curve.depths.count == Int(width) + 1)
        // Three passes of six points, and the least width of an awakening.
        let reach = (18 + 7.5 + 1) / width * (night.end - night.start)
        for (i, depth) in curve.depths.enumerated() {
            let minute = night.start + Double(i) / width * (night.end - night.start)
            let near = night.stages.filter { $0.start <= minute + reach && $0.end >= minute - reach }.map(\.kind.depth)
            #expect(depth <= near.max()! + 1e-9 && depth >= near.min()! - 1e-9, "at \(minute)")
        }
    }

    @Test func longStretchesReachTheirStageInTheirMiddle() {
        let night = night([(.light, 90), (.deep, 90), (.light, 90), (.dreaming, 90), (.awake, 60), (.light, 60)])
        let curve = curve(night)
        for part in night.stages {
            #expect(abs(depth(curve, part.middle, in: night) - part.kind.depth) < 0.01, "\(part.kind)")
        }
    }

    @Test func aShortAwakeningIsASmallBump() {
        let sleep: [(SleepStage, Double)] = [(.light, 200), (.awake, 3), (.light, 200)]
        let short = night(sleep), long = night([(.light, 200), (.awake, 20), (.light, 200)])
        let bump = depth(curve(short), 1201.5, in: short), rise = depth(curve(long), 1210, in: long)
        #expect(bump < SleepStage.light.depth - 0.02 && bump > SleepStage.light.depth - NightCurve.bump)
        #expect(rise < SleepStage.dreaming.depth, "a longer one is a clear rise")
    }

    /// Peaks and valleys come in the order of the night and at their times.
    @Test func keepsOrderAndTimes() {
        let night = night([(.light, 60), (.deep, 40), (.light, 60), (.awake, 12), (.light, 60), (.deep, 40), (.light, 60)])
        let depths = curve(night).depths, half = depths.count / 2
        // The middle of where it is within a hair of a depth.
        let minute = { (depth: Double, range: Range<Int>) in
            let there = range.filter { abs(depths[$0] - depth) < 0.002 }
            return night.start + Double(there.first! + there.last!) / 2 / 360 * (night.end - night.start)
        }
        let first = minute(depths[..<half].max()!, 0..<half), top = minute(depths.min()!, 0..<depths.count)
        let second = minute(depths[half...].max()!, half..<depths.count)
        #expect(abs(first - 1080) < 3 && abs(top - 1166) < 3 && abs(second - 1252) < 3, "\(first) \(top) \(second)")
    }

    @Test func anHourAwakeStaysOnTop() {
        let night = night([(.light, 120), (.awake, 62), (.light, 120)]), curve = curve(night)
        #expect(abs(depth(curve, 1151, in: night) - SleepStage.awake.depth) < 1e-9)
        #expect(abs(depth(curve, 1060, in: night) - SleepStage.light.depth) < 1e-9)
    }

    @Test func oneStageIsStraight() {
        for stage in SleepStage.allCases where stage != .awake {
            #expect(curve(night([(stage, 400)])).depths.allSatisfy { abs($0 - stage.depth) < 1e-9 })
        }
    }

    @Test func withoutStagesItIsOneToneAtOneDepth() {
        let night = NightOfDay.Slept(start: 1000, end: 1400, stages: [], asleep: 400, score: nil)
        #expect(curve(night).depths.allSatisfy { abs($0 - SleepStage.light.depth) < 1e-9 })
        #expect(night.tints(softness: 9).map(\.stage) == [.light])
        #expect(curve(night, width: 0).depths.count == 2)
    }

    @Test(arguments: [usual, threeHours, elevenHours]) func coloursComeInOrderInsideTheirStretch(parts: [(SleepStage, Double)]) {
        let night = night(parts), tints = night.tints(softness: 9)
        #expect(zip(tints, tints.dropFirst()).allSatisfy { $0.minute < $1.minute })
        #expect(tints.allSatisfy { tint in
            night.stages.contains { $0.kind == tint.stage && $0.start <= tint.minute && tint.minute <= $0.end }
        })
        let awake = night.stages.filter { $0.kind == .awake && $0.length >= 5 }.count
        #expect((awake == 0) == !tints.contains { $0.stage == .awake })
    }
}

struct RingNightTests {
    @Test func everyPieceSeesTheWholeNight() throws {
        var ring = Ring(), week = RingWeek(first: 0)
        week.sleep = [night(usual, from: 1360)]
        week.doing = [Stretch(.walking, 1750, 1790)]
        ring.weeks[0] = week
        let last = ring.piece(15, day: 0, measure: .heart), next = ring.piece(0, day: 1, measure: .heart)
        let a = try #require(last.nights.first), b = try #require(next.nights.first)
        #expect(a.start == 10 && b.start == -80 && a.end - a.start == b.end - b.start)
        #expect(zip(a.tints, b.tints).allSatisfy { $0.stage == $1.stage && $0.minute == $1.minute + 90 })
        #expect(!a.tints.contains { $0.stage == .awake }, "nine minutes are no speck on the ring")
        #expect(ring.piece(6, day: 1, measure: .heart).nights.isEmpty)
        #expect(ring.piece(3, day: 1, measure: .heart).doing == [Stretch(.walking, 40, 80)])
    }

    /// The round ends of two that follow each other stay apart.
    @Test(arguments: [320.0, 378]) func endsStayInsideTheirTime(size: Double) {
        let layout = RingLayout(size: size), line = layout.line(from: 100, to: 500)
        let cap = (line.lowerBound - 100) / 1440 * 2 * .pi * layout.band
        #expect(abs(cap - RingLayout.bandWidth / 2) < 1e-9 && line.upperBound == 600 - line.lowerBound)
        #expect(layout.line(from: 100, to: 104) == 102...102, "a dot")
    }
}
