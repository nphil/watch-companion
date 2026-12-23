import Foundation
import Testing
import WatchData
@testable import WatchStore

/// How long the app waits with much data. Run with `WATCH_STORE_SPEED=<days>` in a release build (README).
struct SpeedTests {
    static let days = ProcessInfo.processInfo.environment["WATCH_STORE_SPEED"].flatMap(Int.init)

    /// A day as the watch records it: heart rate, stress, Body Battery and breathing every minute, plus totals.
    static func day(_ day: Int) -> [UInt8] {
        let start = midnight + day * 86400
        var writer = writer(type: 32, created: start)
        writer.message(103, [.time(start), .u32(0, start), .u32(5, 1700)], local: 1)
        for minute in 0..<1440 {
            let time = start + minute * 60
            writer.message(55, [.time(time), .u8(27, 50 + minute % 37), .code(5, 6), .u32(3, minute * 5),
                                .u16(19, minute / 3)], local: 2)
            writer.message(227, [.u32(1, time), .i16(0, minute % 90), .i8(3, 20 + minute % 70)], local: 3)
            writer.message(297, [.time(time), .u16(0, 1300 + minute % 400)], local: 4)
        }
        return writer.file()
    }

    static func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let time = try ContinuousClock().measure(body)
        return Double(time.components.attoseconds) / 1e15 + Double(time.components.seconds) * 1000
    }

    @Test(.enabled(if: days != nil))
    func todayAndOneImport() throws {
        let days = Self.days!
        let scratch = try Scratch(), store = scratch.store
        var imports: [Double] = []
        for day in 0..<days {
            let bytes = Self.day(day)
            imports.append(try Self.milliseconds { try store.importFile(bytes, defaultUTCOffset: 0) })
        }
        let last = LocalDay(daysSince1970: firstDay.daysSince1970 + days - 1)
        let from = unixMidnight + (days - 1) * 86400

        // A fresh connection, as at launch: opening, then everything the Today screen shows.
        var opened: WatchStore?
        let open = try Self.milliseconds { opened = try scratch.open() }
        let fresh = try #require(opened)
        func today() throws {
            _ = try fresh.day(last)
            _ = try fresh.nights(on: last)
            _ = try fresh.activities(limit: 3)
            for metric in Metric.allCases { _ = try fresh.latest(metric) }
            for metric in [Metric.heartRate, .stress, .bodyBattery, .respiration] {
                _ = try fresh.buckets(metric, from: from, to: from + 86400, count: 96)
            }
            for value in [DayValue.steps, .restingHeartRate, .hrvLastNight, .sleepMinutes] {
                _ = try fresh.usualRange(value, before: last)
            }
        }
        let first = try Self.milliseconds { try today() }
        let again = try Self.milliseconds { try today() }
        let all = try Self.milliseconds {
            _ = try fresh.buckets(.heartRate, from: unixMidnight, to: from + 86400, count: 200)
        }
        let pending = try Self.milliseconds { _ = try fresh.pending(.homeAssistant, limit: 2000) }
        let size = (try FileManager.default.subpathsOfDirectory(atPath: scratch.folder.path)).reduce(into: [0, 0]) {
            let bytes = (try? FileManager.default.attributesOfItem(
                atPath: scratch.folder.appending(path: $1).path)[.size] as? Int) ?? 0
            $0[$1.hasPrefix("files") ? 1 : 0] += bytes
        }
        let ordered = imports.sorted()
        print("""
            \(days) days: import median \(ordered[ordered.count / 2]) ms, worst \(ordered.last!) ms; \
            open \(open) ms; Today first \(first) ms, again \(again) ms; whole span in 200 buckets \(all) ms; \
            2000 pending \(pending) ms; database \(size[0] / 1024) KB, files \(size[1] / 1024) KB
            """)
    }
}
