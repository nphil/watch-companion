import Foundation
import Testing
import WatchData
import WatchStore

@testable import ScreenData

/// A way made of stretches: metres a second and how long, one point a second.
private func track(_ stretches: [(speed: Double, seconds: Int)], from start: Double = 1_000_000) -> Track {
    var track = Track()
    var time = start, metres = 0.0
    track.append(TrackPoint(time: Date(timeIntervalSince1970: time), distance: 0, heartRate: 120))
    for (speed, seconds) in stretches {
        for _ in 0..<seconds {
            time += 1
            metres += speed
            track.append(TrackPoint(time: Date(timeIntervalSince1970: time), distance: metres, heartRate: 120))
        }
    }
    return track
}

private func splits(_ track: Track, pauses: [DateInterval] = [], unit: Double) -> [Split] {
    Split.along(TrackLine(track, pauses: pauses, byDistance: true), track: track, unit: unit)
}

struct SplitTests {
    @Test func cutsByUnitWithAShortLastPart() {
        let way = track([(2, 1250)])  // 2.5 km
        let km = splits(way, unit: 1000)
        #expect(km.map(\.number) == [1, 2, 3])
        #expect(km.map { Int($0.seconds.rounded()) } == [500, 500, 250])
        #expect(km.map(\.isPartial) == [false, false, true])
        #expect(Int(km[2].metres!.rounded()) == 500)
        let miles = splits(way, unit: 1609.344)
        #expect(miles.count == 2 && miles[1].isPartial)
        #expect(Int(miles[0].seconds.rounded()) == 805)
    }

    @Test func pausesDoNotCount() {
        // 500 s, a pause of 600 s, 500 s: two full splits of 500 s each.
        var way = track([(2, 500)])
        let pause = DateInterval(start: Date(timeIntervalSince1970: 1_000_500), duration: 600)
        let second = track([(2, 500)], from: 1_001_100)
        for i in 0..<second.count {
            var point = second[i]
            point.distance = point.distance! + 1000
            way.append(point)
        }
        let km = splits(way, pauses: [pause], unit: 1000)
        #expect(km.map { Int($0.seconds.rounded()) } == [500, 500])
    }

    @Test func onlyPressedLapsCount() {
        let automatic = [Lap(timerTime: 400, distance: 1609.3), Lap(timerTime: 410, distance: 1609.4), Lap(timerTime: 90, distance: 300)]
        #expect(Split.laps(automatic, hasWay: true).isEmpty)
        let pressed = [Lap(timerTime: 400, distance: 800), Lap(timerTime: 120, distance: 250), Lap(timerTime: 400, distance: 900)]
        #expect(Split.laps(pressed, hasWay: true).map(\.number) == [1, 2, 3])
        // Sets of a strength workout have no way: every lap is one.
        #expect(Split.laps([Lap(timerTime: 40), Lap(timerTime: 45)], hasWay: false).count == 2)
        #expect(Split.laps([Lap(timerTime: 40)], hasWay: false).isEmpty)
    }

    @Test func fastestIsAFullOne() {
        let bars = SplitBars(splits(track([(2, 500), (4, 250), (5, 60)]), unit: 1000))
        #expect(bars.fastest == 2)
        #expect(bars.lengths.count == 3 && bars.lengths[2] == 1)
    }
}

struct SmoothingTests {
    @Test func aStopIsAGapAndNotASpike() {
        let way = track([(2.5, 100), (0, 120), (2.5, 100)])
        let line = TrackLine(way, pauses: [], byDistance: false)
        let speeds = line.speeds(standing: 0.4)
        #expect(speeds[50]! > 2.4 && speeds[50]! < 2.6)
        #expect(speeds[160] == nil)
        #expect(speeds.compactMap { $0 }.allSatisfy { $0 < 2.6 })
    }

    @Test func nothingIsMeasuredAcrossAPause() {
        // The watch was off for ten minutes while its wearer went on by two kilometres.
        var way = track([(2, 100)])
        way.append(TrackPoint(time: Date(timeIntervalSince1970: 1_000_700), distance: 2200))
        way.append(TrackPoint(time: Date(timeIntervalSince1970: 1_000_701), distance: 2202))
        let line = TrackLine(way, pauses: [], byDistance: true)
        #expect(line.breaks.count == 1)
        #expect(line.speeds(standing: 0.4).compactMap { $0 }.allSatisfy { $0 < 2.1 })
    }
}

struct SameWayTests {
    private func line(from: (Double, Double) = (38.57, -78.29), shift: Double = 0, length: Int = 100, turn: Int = 50)
        -> [ActivityWay.Position] {
        // North, then east; about 11 m between points.
        (0..<length).map { i in
            ActivityWay.Position(latitude: from.0 + Double(min(i, turn)) * 0.0001,
                                 longitude: from.1 + shift + Double(max(i - turn, 0)) * 0.000128)
        }
    }

    private func way(_ id: String, _ line: [ActivityWay.Position]) -> ActivityWay {
        ActivityWay(id: id, sport: "hiking", start: 0, line: line)
    }

    @Test func tellsTheSameWayFromOthers() {
        let mine = line()
        let others = [
            way("same", line(shift: 0.0001)), way("back", Array(line().reversed())),
            way("elsewhere", line(from: (38.6, -78.29))), way("longer", line(length: 140)),
            way("other", line(turn: 5)),
        ]
        #expect(SameWay.matches(mine, among: others) == ["same"])
    }

    @Test func aLoopWalkedTheOtherWayRoundIsTheSame() {
        let loop = (0...120).map { i in
            let a = Double(i) / 120 * 2 * Double.pi
            return ActivityWay.Position(latitude: 38.57 + 0.004 * sin(a), longitude: -78.29 + 0.005 * (1 - cos(a)))
        }
        #expect(SameWay.matches(loop, among: [way("back", loop.reversed())]) == ["back"])
    }

    @Test func aThousandWaysAreQuick() {
        let mine = line()
        let others = (0..<1000).map { way("\($0)", line(shift: 0.00001 * Double($0 % 7))) }
        let began = Date()
        #expect(SameWay.matches(mine, among: others).count == 1000)
        // Debug build, a busy machine and the worst case: all of them the same. Quadratic work would take minutes.
        #expect(Date().timeIntervalSince(began) < 15)
    }
}
