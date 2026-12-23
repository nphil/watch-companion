import Foundation
import Testing
@testable import GarminFiles
import WatchData

/// Reads the real watch's files. They hold personal data, so they stay outside this repository (`captures/fit` in
/// the notes repository, around this checkout or next to it); without them these tests are skipped.
struct RealFileTests {
    static let folder: URL = {
        let around = URL(filePath: #filePath).appending(path: "../../../../../..").standardizedFileURL
        let places = [around.appending(path: "captures/fit"), around.appending(path: "garmin/captures/fit")]
        return places.first { FileManager.default.fileExists(atPath: $0.path) } ?? places[0]
    }()
    static let files: [URL] = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
        .allObjects as? [URL] ?? [])
        .filter { $0.pathExtension == "fit" }.sorted { $0.path < $1.path }

    static func read(_ url: URL) throws -> GarminFile {
        try GarminFile([UInt8](try Data(contentsOf: url)))
    }

    @Test(.enabled(if: !files.isEmpty), arguments: files)
    func readsCleanly(url: URL) throws {
        let watch = try Self.read(url)
        #expect(watch.integrity.isIntact)
        #expect(watch.identity.type != nil && watch.identity.serial != nil)
    }

    /// Values a person can have. The bounds are wide: they catch a wrong field or scale, not an unusual day.
    @Test(.enabled(if: !files.isEmpty))
    func holdsPlausibleValues() throws {
        for url in Self.files {
            let watch = try Self.read(url)
            let created = watch.identity.created
            guard let monitoring = watch.monitoring else {
                #expect(watch.solar.allSatisfy { (0...100).contains($0.level) })
                continue
            }
            let written = try #require(created)
            // Times rebuilt from 16 bits must stay in the days before the file was closed.
            let window = written.addingTimeInterval(-36 * 3600)...written.addingTimeInterval(12 * 3600)
            #expect(monitoring.heartRate.allSatisfy { window.contains($0.time) && (35...200).contains($0.value) })
            #expect(monitoring.stress.allSatisfy { (0...100).contains($0.value) })
            #expect(monitoring.bodyBattery.allSatisfy { (5...100).contains($0.value) })
            #expect(monitoring.breathing.allSatisfy { (5...40).contains($0.value) })
            #expect(monitoring.bloodOxygen.allSatisfy { (70...100).contains($0.value.percent) })
            #expect(monitoring.altitude.allSatisfy { (-430...6000).contains($0.value) })
            #expect(monitoring.restingHeartRate.allSatisfy { (30...120).contains($0.average ?? 60) })
            #expect(monitoring.totals.allSatisfy { ($0.steps ?? 0) < 100_000 && ($0.activeCalories ?? 0) < 10_000 })
            #expect(monitoring.increments.allSatisfy { $0.start <= $0.end })
        }
    }

    /// Added up over all files, the increments of a day give the day's last totals.
    @Test(.enabled(if: !files.isEmpty))
    func addsUpToTheDayTotals() throws {
        let monitoring = try Self.files.compactMap { try Self.read($0).monitoring }
        let totals = monitoring.flatMap(\.totals)
        let offset = try #require(monitoring.first?.utcOffset)
        struct Day: Hashable {
            var day: LocalDay
            var activity: ActivityType
        }
        var last: [Day: Int] = [:], sum: [Day: Int] = [:]
        for total in totals.sorted(by: { $0.time < $1.time }) {
            guard let calories = total.activeCalories, calories > 0 else { continue }
            last[Day(day: total.day, activity: total.activity)] = calories
        }
        for increment in ActivityIncrement.between(totals, utcOffset: offset) {
            sum[Day(day: increment.day, activity: increment.activity), default: 0] += increment.activeCalories
        }
        #expect(sum.filter { $0.value > 0 } == last)
    }

    /// Prints what was read, for a person to judge. Run with `--filter summary`; values are personal.
    @Test(.enabled(if: !files.isEmpty && ProcessInfo.processInfo.environment["WATCH_DATA_SUMMARY"] != nil))
    func summary() throws {
        func range<Value: Comparable>(_ values: [Value]) -> String {
            guard let low = values.min(), let high = values.max() else { return "none" }
            return "\(values.count) in \(low)...\(high)"
        }
        for url in Self.files {
            let watch = try Self.read(url)
            var line = "\(url.lastPathComponent): \(watch.kind), offset \(watch.utcOffset / 3600) h, "
            line += "days \(watch.days.map { $0.components.day! })"
            if let m = watch.monitoring {
                line += "\n  heart \(range(m.heartRate.map(\.value))), stress \(range(m.stress.map(\.value)))"
                line += "\n  body battery \(range(m.bodyBattery.map(\.value))), breathing \(range(m.breathing.map(\.value)))"
                line += "\n  blood oxygen \(range(m.bloodOxygen.map(\.value.percent))), altitude \(range(m.altitude.map(\.value)))"
                line += "\n  resting \(range(m.restingHeartRate.compactMap(\.average))), goal \(m.stepGoal ?? -1), rest energy \(m.restingEnergyPerDay ?? -1)"
                line += "\n  totals \(m.totals.count), steps \(range(m.totals.compactMap(\.steps))), states \(m.activityStates.count)"
                line += "\n  increments steps \(m.increments.reduce(0) { $0 + $1.steps }), intensity \(m.intensityMinutes.count)/\(m.intensityTotals.count), climbs \(m.climbTotals.count)"
            }
            if !watch.solar.isEmpty { line += "\n  solar \(range(watch.solar.map(\.level)))" }
            if let t = watch.metrics {
                line += "\n  vo2max \(t.vo2Max.count), recovery \(t.recovery.count), acclimatization \(t.acclimatization.count), sleep need \(t.sleepNeed.count), thresholds \(t.thresholds.count)"
            }
            print(line)
        }
    }
}
