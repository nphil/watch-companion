import Foundation
import WatchData

/// What the files on the shelf say about today, to compare with the watch's own screens.
struct TodayReading: Equatable, Sendable {
    var steps: Int?
    var heartRate: Int?
    var restingHeartRate: Int?
    var stress: Int?
    var bodyBattery: Int?
    /// Seconds asleep in the newest night.
    var sleep: TimeInterval?
    var newest: Date?

    /// Takes the files of the last days; reads and decodes them, so not on the main thread.
    init(_ files: [URL], reader: any WatchReader, now: Date = .now,
         utcOffset: Int = TimeZone.current.secondsFromGMT()) {
        let reports = files.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { reader.read([UInt8]($0), defaultUTCOffset: utcOffset) }
        }
        let today = LocalDay(now, utcOffset: utcOffset)
        let monitoring = reports.compactMap(\.monitoring)
        // Files overlap, so the totals of all of them go in together.
        steps = ActivityIncrement.between(monitoring.flatMap(\.totals), utcOffset: utcOffset)
            .filter { $0.day == today }.map(\.steps).reduce(nil) { ($0 ?? 0) + $1 }
        func latest(_ samples: [Sample<Int>]) -> Sample<Int>? { samples.max { $0.time < $1.time } }
        let heart = latest(monitoring.flatMap(\.heartRate))
        heartRate = heart?.value
        newest = heart?.time
        stress = latest(monitoring.flatMap(\.stress))?.value
        bodyBattery = latest(monitoring.flatMap(\.bodyBattery))?.value
        restingHeartRate = monitoring.flatMap(\.restingHeartRate).max { $0.time < $1.time }?.today
        let night = reports.compactMap(\.sleep).max { ($0.end ?? .distantPast) < ($1.end ?? .distantPast) }
        sleep = night.flatMap { night in
            night.stages.isEmpty ? nil : night.stages.filter { $0.level != .awake }.reduce(0) {
                $0 + $1.end.timeIntervalSince($1.start)
            }
        }
    }
}
