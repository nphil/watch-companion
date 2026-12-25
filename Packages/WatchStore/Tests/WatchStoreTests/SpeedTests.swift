import Foundation
import Testing
import WatchData
@testable import WatchStore

/// Years with a watch, made up from nothing but the name of a piece, so that only the store is measured.
struct YearsReader: WatchReader {
    var version = 1
    /// Added to every heart rate.
    var more = 0

    /// The day's file, then the night's, and every other day a recording.
    static func pieces(day: Int) -> [String] {
        ["day \(day)", "night \(day)"] + (day.isMultiple(of: 2) ? ["outing \(day)"] : [])
    }

    static func start(of day: Int) -> Int { unixMidnight + day * 86400 }

    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }

    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        let name = String(decoding: bytes, as: UTF8.self), words = name.split(separator: " ")
        guard words.count == 2, let day = Int(words[1]) else { return nil }
        let start = Self.start(of: day)
        func date(_ second: Int) -> Date { Date(timeIntervalSince1970: Double(start + second)) }
        var report = WatchReport(key: name.replacing(" ", with: "-"))
        switch words[0] {
        case "day":
            var monitoring = Monitoring()
            for minute in 0..<1440 {
                let time = date(minute * 60)
                monitoring.heartRate.append(Sample(time: time, value: 50 + (minute * 7 + day) % 60 + more))
                monitoring.stress.append(Sample(time: time, value: (minute + day) % 90))
                monitoring.bodyBattery.append(Sample(time: time, value: 20 + minute / 20))
                monitoring.breathing.append(Sample(time: time, value: 13 + Double(minute % 40) / 10))
                if minute.isMultiple(of: 5) {
                    monitoring.totals.append(ActivityTotal(time: time, day: LocalDay(daysSince1970: start / 86400), activity: .walking,
                                                           steps: minute * 6, distance: Double(minute) * 4, activeCalories: minute / 3))
                }
            }
            report.monitoring = monitoring
        case "night":
            var sleep = Sleep()
            (sleep.start, sleep.end, sleep.score) = (date(1800), date(27000), SleepScore(overall: 60 + day % 40))
            sleep.stages = (0..<28).map {
                SleepStage(start: date(1800 + $0 * 900), end: date(2700 + $0 * 900), level: [.light, .deep, .rem, .awake][$0 % 4])
            }
            report.sleep = sleep
        case "outing":
            var activity = Activity()
            let seconds = 5400
            activity.sessions = [ActivitySession(sport: .hiking, start: date(36000), timerTime: Double(seconds), distance: 9000)]
            activity.track.reserveCapacity(seconds)
            for second in 0..<seconds {
                let turn = Double(second) / 300
                activity.track.append(TrackPoint(
                    time: date(36000 + second), latitude: 38.57 + Double(second) * 1e-5 + sin(turn) * 0.002 + sin(turn * 9) * 2e-4,
                    longitude: -78.29 + cos(turn) * 0.003, altitude: 900, distance: Double(second) * 1.6, heartRate: 110 + second % 30))
            }
            report.activity = activity
        default: return nil
        }
        return report
    }
}

/// How long the app waits with years of data. `WATCH_STORE_YEARS=5`, in a release build (README).
struct SpeedTests {
    static let years = ProcessInfo.processInfo.environment["WATCH_STORE_YEARS"].flatMap(Int.init)

    /// The best of a few runs: the machine has other things to do.
    static func milliseconds(_ runs: Int = 5, _ body: () throws -> Void) rethrows -> String {
        var best = Duration.seconds(9999)
        for _ in 0..<runs { best = min(best, try ContinuousClock().measure(body)) }
        return String(format: "%.1f ms", Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1000)
    }

    @Test(.enabled(if: years != nil)) func yearsInTheStore() async throws {
        let days = Self.years! * 365
        let scratch = try Scratch(reader: YearsReader()), store = scratch.store
        let files = (0..<days).flatMap(YearsReader.pieces).map { Array($0.utf8) }
        print("\(files.count) files; importing them:", try Self.milliseconds(1) {
            for start in stride(from: 0, to: files.count, by: 100) {
                _ = try store.importFiles(Array(files[start..<min(start + 100, files.count)]), defaultUTCOffset: 0)
            }
        })
        let first = firstDay, last = LocalDay(daysSince1970: firstDay.daysSince1970 + days - 1)
        let from = YearsReader.start(of: days - 1)
        print("open:", try Self.milliseconds { _ = try scratch.open(YearsReader()) })
        let fresh = try scratch.open(YearsReader())
        print("today:", try Self.milliseconds {
            _ = try (fresh.day(last), fresh.nights(on: last), fresh.activities(limit: 3))
            for metric in Metric.allCases { _ = try fresh.latest(metric) }
            for metric in [Metric.heartRate, .stress, .bodyBattery, .respiration] {
                _ = try fresh.buckets(metric, from: from, to: from + 86400, count: 96)
            }
            for value in [DayValue.steps, .restingHeartRate, .hrvLastNight, .sleepMinutes] {
                _ = try fresh.usualRange(value, before: last)
            }
        })
        print("usual range:", try Self.milliseconds { _ = try fresh.usualRange(.sleepMinutes, before: last) })
        print("40 activities:", try Self.milliseconds { _ = try fresh.activities(limit: 40) })
        print("all activities:", try Self.milliseconds { _ = try fresh.activities(limit: 2000) })
        print("ways:", try Self.milliseconds { _ = try fresh.ways() })
        print("days:", try Self.milliseconds { _ = try fresh.days(from: first, through: last) })
        print("nights:", try Self.milliseconds { _ = try fresh.nights(from: first, through: last) })
        print("daily:", try Self.milliseconds { _ = try fresh.daily(.heartRate, from: first, through: last) })
        print("holdings:", try Self.milliseconds { _ = try fresh.holdings() })
        print("2000 pending:", try Self.milliseconds { _ = try fresh.pending(.homeAssistant, limit: 2000) })
        print("one more day:", try Self.milliseconds(1) { try store.importFile(Array("day \(days)".utf8), defaultUTCOffset: 0) })
        for (version, more) in [(2, 0), (3, 1)] {
            let newer = try scratch.open(YearsReader(version: version, more: more)), started = ContinuousClock.now
            let reading = Task { try await newer.readAgain() }
            // What a file of the watch waits for while all others are read again.
            var longest = Duration.zero, isDone = false
            while !isDone {
                try await Task.sleep(for: .milliseconds(100))
                isDone = newer.isReadingAgain.withLock { !$0 }
                let asked = ContinuousClock.now
                try newer.importFile(Array("day \(days)".utf8), source: "\(asked)", defaultUTCOffset: 0)
                longest = max(longest, .now - asked)
            }
            print("all \(try await reading.value) read again, \(more == 0 ? "nothing" : "every sample") different:", ContinuousClock.now - started,
                  "a file waited at most", longest)
        }
        let size = try FileManager.default.attributesOfItem(atPath: scratch.folder.appending(path: "watch.sqlite").path)[.size]
        print("database:", (size as? Int ?? 0) >> 20, "MB")
    }
}
