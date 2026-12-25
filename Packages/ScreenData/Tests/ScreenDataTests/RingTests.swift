import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

/// Hands out one prepared report for each file.
struct FixedReader: WatchReader {
    var reports: [WatchReport]
    let version = 1
    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? { reports[Int(bytes[0])] }
    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }
}

/// Everything the tests store; gone when they end.
let testFolder: URL = {
    atexit { try? FileManager.default.removeItem(at: testFolder) }
    return FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
}()

func pages(_ reports: [WatchReport]) throws -> Pages {
    let folder = testFolder.appending(path: UUID().uuidString)
    let store = try WatchStore(folder: folder, reader: FixedReader(reports: reports))
    for i in reports.indices { _ = try store.importFile([UInt8(i)], defaultUTCOffset: 0) }
    return Pages(store: store, phoneOffset: 0)
}

func heart(_ from: Int, _ to: Int, value: Int, every: Int = 60) -> [Sample<Int>] {
    stride(from: from, to: to, by: every).map { Sample(time: Date(timeIntervalSince1970: Double($0)), value: value) }
}

struct RingLayoutTests {
    @Test func aDayIsOnceRound() {
        #expect(RingLayout.angle(of: 0) == 0)
        #expect(abs(RingLayout.angle(of: 360) - .pi / 2) < 1e-9)
        #expect(abs(RingLayout.angle(of: -360) - .pi * 1.5) < 1e-9)
        #expect(abs(RingLayout.angle(of: 1440 * 20_000 + 720) - .pi) < 1e-6)
    }

    /// With 4 PM under the mark: the last hours are today's, what is more than three hours ahead is yesterday's.
    @Test func piecesTurnOverBehindTheWindow() {
        let shown = 1440.0 * 10 + 16 * 60
        #expect(RingLayout.day(ofPiece: 10, shown: shown) == 10)
        #expect(RingLayout.day(ofPiece: 12, shown: shown) == 10)
        #expect(RingLayout.day(ofPiece: 13, shown: shown) == 9)
        #expect(RingLayout.day(ofPiece: 0, shown: shown) == 10)
        // Just after midnight the ring is yesterday's but for the first hours.
        #expect(RingLayout.day(ofPiece: 0, shown: 1440 * 10 + 5) == 10)
        #expect(RingLayout.day(ofPiece: 5, shown: 1440 * 10 + 5) == 9)
        for t in stride(from: 0.0, to: 1440, by: 7) {
            let a = shown + t, same = RingLayout.step(shown: a) == RingLayout.step(shown: a + 7)
            let days = { (s: Double) in (0..<16).map { RingLayout.day(ofPiece: $0, shown: s) } }
            #expect(!same || days(a) == days(a + 7))
        }
    }

    @Test func aTouchFindsItsMoment() throws {
        let ring = RingLayout(size: 378)
        let shown = 1440.0 * 10 + 960
        for back in [-150.0, 0, 200, 700, 1200] {
            let turn = RingLayout.turn(of: shown - back, shown: shown)
            let found = try #require(ring.moment(x: sin(turn) * ring.band, y: -cos(turn) * ring.band, shown: shown))
            #expect(abs(found - (shown - back)) < 1e-6)
        }
        #expect(ring.moment(x: 10, y: 10, shown: shown) == nil)
    }

    @Test func namesStayInsideAndClearOfTheMark() {
        let ring = RingLayout(size: 378)
        for i in 0..<48 {
            let place = ring.namePlace(turn: Double(i) / 48 * 2 * .pi, width: 36, height: 16)
            #expect(hypot(abs(place.x) + 18, abs(place.y) + 8) < ring.names + 0.5)
        }
        #expect(!ring.showsName(x: 0, y: -120, width: 36, height: 16))
        #expect(ring.showsName(x: 0, y: 120, width: 36, height: 16))
        #expect(!ring.showsName(x: 100, y: -110, width: 36, height: 16))
    }
}

struct MotionTests {
    let range = 1000.0...5000.0

    @Test func restsOnFiveMinutesOrOnNow() {
        #expect(Glide.release(from: 3003, velocity: 0, within: range).target == 3005)
        #expect(Glide.release(from: 4900, velocity: 400, within: range).target == 5000)
        #expect(Glide.release(from: 1100, velocity: -9000, within: range).target == 1000)
        #expect(Glide.release(from: 5050, velocity: 0, within: range).target == 5000)
    }

    @Test func startsWhereItIsAndArrives() {
        let glide = Glide.release(from: 3000, velocity: 600, within: range)
        #expect(abs(glide.place(at: 0) - 3000) < 1e-9)
        #expect(abs(glide.place(at: 0.01) - 3006) < 0.5)
        #expect(!glide.isOver(at: 0.05))
        #expect(glide.isOver(at: 4))
        #expect(Glide(from: 0, to: 900, response: 0.38).isOver(at: 1.2))
    }

    @Test func theEndGivesLessAndLess() {
        #expect(Glide.rubber(10) < 6)
        #expect(Glide.rubber(5000) < 260)
        #expect(Glide.rubber(-100) == -Glide.rubber(100))
    }
}

struct ClockTests {
    @Test func offsetsFollowTheWatch() {
        let offsets = ClockOffsets([Point(time: 100, value: -300), Point(time: 5000, value: -300), Point(time: 9000, value: 60)],
                                   otherwise: 0)
        #expect(offsets.offset(at: 0) == -18000)
        #expect(offsets.offset(at: 8999) == -18000)
        #expect(offsets.offset(at: 9000) == 3600)
        #expect(ClockOffsets([], otherwise: 7200).offset(at: 5) == 7200)
    }

    @Test func writesDegreesAsThePhoneIsSet() {
        let us = Words(locale: Locale(identifier: "en_US")), british = Words(locale: Locale(identifier: "en_GB"))
        #expect(us.temperature(7.8) == "46°" && british.temperature(7.8) == "8°")
        #expect(us.temperature(-17.9) == "0°" && british.temperature(-0.3) == "0°" && british.temperature(-6.2) == "-6°")
        #expect(us.temperatures(3.3...7.8) == "38° to 46°" && british.temperatures(7.6...8.3) == "8°")
    }

    @Test func writesTimesAsThePhoneIsSet() {
        let us = Words(locale: Locale(identifier: "en_US")), german = Words(locale: Locale(identifier: "de_DE"))
        #expect(us.clock(16 * 60 + 12) == ("4:12", "PM"))
        #expect(us.clock(5) == ("12:05", "AM"))
        #expect(german.clock(16 * 60 + 2) == ("16:02", nil))
        #expect(us.hour(0) == "12 AM")
        #expect(us.hour(12) == "12 PM")
        #expect(us.length(467) == "7\u{A0}h\u{A0}47\u{A0}m")
        #expect(us.distance(17864) == "11.1 mi")
        #expect(german.distance(17864) == "17,9 km")
        #expect(us.ago(130) == "2 hours ago")
        #expect(us.pace(1609.344 / 600) == "10:00 /mi")
        #expect(us.wind(5.36) == "12 mph" && german.wind(5.36) == "19 km/h")
        #expect(us.dated(20809, today: 20809) == "Today, Dec 22")
        #expect(us.dated(20806, today: 20809) == "Saturday, Dec 19")
        #expect(us.day(20793, today: 20809) == "Dec 6")
    }

    /// The almanac for the sample town, 22 December 2026: 7:38 AM and 5:23 PM.
    @Test func daylightIsRight() throws {
        let sun = try #require(Sun.daylight(day: 20809, at: Place(latitude: 35.43, longitude: -83.45), offset: -18000))
        #expect(abs(Clock.ofDay(sun.rise) - 458) < 3)
        #expect(abs(Clock.ofDay(sun.set) - 1044) < 3)
        #expect(Sun.daylight(day: 20809, at: Place(latitude: 75, longitude: 20), offset: 3600) == nil)
    }
}

struct RingReaderTests {
    let day = 20809

    @Test func gapsStayEmpty() throws {
        let start = day * 86400
        var monitoring = Monitoring()
        monitoring.heartRate = heart(start + 3600, start + 7200, value: 60) + heart(start + 10800, start + 14400, value: 80)
        let ring = try pages([WatchReport(monitoring: monitoring)]).ring(around: nil, keeping: Ring(), isNew: false)
        let m = Double(day * 1440)
        #expect(ring.value(.heart, at: m + 70) == 60)
        #expect(ring.value(.heart, at: m + 150) == nil)
        #expect(ring.isWorn(at: m + 70) && !ring.isWorn(at: m + 150) && ring.isWorn(at: m + 200))
        #expect(!ring.isWorn(at: m + 20))
        #expect(ring.range?.lowerBound == m + 60)
        #expect(ring.range?.upperBound == m + 239)
        let piece = ring.piece(1, day: day, measure: .heart)  // 1:30 to 3:00
        #expect(piece.bars.map { $0 != nil } == [true, true, true, false, false, false, false, false, false])
        #expect(ring.piece(0, day: day - 400, measure: .heart).bars.allSatisfy { $0 == nil })
    }

    @Test func nothingYetIsNothing() throws {
        let ring = try pages([]).ring(around: nil, keeping: Ring(), isNew: true)
        #expect(ring.range == nil && ring.weeks.isEmpty)
    }

    /// Totals start again at midnight, and the steps of both days are counted where they were made.
    @Test func midnightPartsTheTotals() throws {
        let start = day * 86400
        var monitoring = Monitoring()
        monitoring.heartRate = heart(start - 7200, start + 7200, value: 60)
        func total(_ t: Int, _ steps: Int, _ day: Int) -> ActivityTotal {
            ActivityTotal(time: Date(timeIntervalSince1970: Double(t)), day: LocalDay(daysSince1970: day), activity: .walking, steps: steps)
        }
        monitoring.totals = [total(start - 3600, 900, day - 1), total(start - 600, 1000, day - 1),
                             total(start, 1100, day - 1), total(start + 600, 40, day)]
        let ring = try pages([WatchReport(monitoring: monitoring)]).ring(around: nil, keeping: Ring(), isNew: false)
        let m = Double(day * 1440)
        #expect(ring.daySoFar(at: m - 1)?.steps == 1100)
        #expect(ring.daySoFar(at: m - 1)?.hours[23] == 1100)
        #expect(ring.daySoFar(at: m + 5)?.steps == 0)
        #expect(ring.daySoFar(at: m + 15)?.steps == 40)
        #expect(ring.value(.steps, at: m + 12) == 40)
        #expect(ring.value(.steps, at: m + 30) == 0)
    }

    /// The night the clocks go back: the second one o'clock lands on the first, nothing moves later in the day.
    @Test func clocksGoingBackKeepTheirPlace() throws {
        let start = day * 86400 + 4 * 3600  // midnight at UTC-4
        func report(_ from: Int, _ to: Int, _ value: Int, offset: Int) -> WatchReport {
            var monitoring = Monitoring()
            monitoring.utcOffset = offset
            monitoring.heartRate = heart(from, to, value: value)
            monitoring.totals = [ActivityTotal(time: Date(timeIntervalSince1970: Double(from)), day: LocalDay(daysSince1970: day),
                                               activity: .walking, steps: 1)]
            return WatchReport(utcOffset: offset, monitoring: monitoring)
        }
        let ring = try pages([report(start, start + 7200, 50, offset: -4 * 3600),
                              report(start + 7200, start + 6 * 3600, 70, offset: -5 * 3600)])
            .ring(around: nil, keeping: Ring(), isNew: false)
        let m = Double(day * 1440)
        #expect(ring.value(.heart, at: m + 30) == 50)
        #expect(ring.value(.heart, at: m + 90) == 70)
        #expect(ring.value(.heart, at: m + 150) == 70)
        #expect(ring.range?.upperBound == m + 5 * 60 - 1)
    }

    @Test func aNightWithoutTheWatchIsFound() {
        var values = [Float](repeating: 60, count: 2 * 288)
        for i in 265..<376 { values[i] = .nan }
        #expect(Pages.gap(values, night: 288) == 265..<376)
        for i in 265..<376 { values[i] = i % 30 == 0 ? 60 : .nan }
        #expect(Pages.gap(values, night: 288) == nil)
    }
}
