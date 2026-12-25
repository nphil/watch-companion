import Foundation
import WatchData

/// Reads the data of a made-up brand, for tests of what comes after reading. It is lines of text, each ended by a
/// line feed, with times in Unix seconds:
///
///     pretend <created> <utc offset>     first; together with its start a piece is known again by it
///     minute <time> <heart rate> <steps since local midnight>
///     sleep <start> <end> <score>
///     stage <start> <end> <`SleepLevel` raw value>
///     workout <start> <seconds> <lowest heart rate>      a run; a point every 20 s: the lowest, 2 more, 4 more
///     hike <start> <seconds> <lowest heart rate>         the same with a way: 20 m farther north with every point
///     recovery <time> <minutes>
///     acute <time> <training load>
///     week <time> <training load> <optimal from> <optimal to>
///     vo2 <time> <ml/kg/min> <`Sport` raw value>
public struct PretendReader: WatchReader {
    public var version: Int

    public init(version: Int = 1) { self.version = version }

    /// A half written last line is left out, and the piece is not intact.
    public func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        var lines = String(decoding: bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        let isIntact = lines.removeLast().isEmpty
        let header = lines.first?.split(separator: " ") ?? []
        guard header.count == 3, header[0] == "pretend", let offset = Int(header[2]) else { return nil }

        var monitoring = Monitoring(), sleep = Sleep(), metrics = TrainingMetrics()
        var activity: Activity?
        monitoring.utcOffset = offset
        for line in lines.dropFirst() {
            let words = line.split(separator: " ")
            let numbers = words.dropFirst().compactMap { Int($0) }
            let counts = ["recovery": 2, "acute": 2, "week": 4]
            guard let word = words.first.map(String.init), numbers.count == counts[word] ?? 3 else { return nil }
            let time = Date(timeIntervalSince1970: Double(numbers[0]))
            var end: Date { Date(timeIntervalSince1970: Double(numbers[1])) }
            switch word {
            case "minute":
                monitoring.heartRate.append(Sample(time: time, value: numbers[1]))
                // Steps stamped exactly midnight close the day before; none there open the new day.
                let day = LocalDay(numbers[2] == 0 ? time : time - 1, utcOffset: offset)
                monitoring.totals.append(ActivityTotal(time: time, day: day, activity: .walking, steps: numbers[2]))
            case "sleep":
                (sleep.start, sleep.end, sleep.score) = (time, end, SleepScore(overall: numbers[2]))
            case "stage":
                guard let level = SleepLevel(rawValue: numbers[2]) else { return nil }
                sleep.stages.append(SleepStage(start: time, end: end, level: level))
            case "workout", "hike":
                let isHike = word == "hike"
                var run = Activity()
                run.sessions = [ActivitySession(sport: isHike ? .hiking : .running, start: time, timerTime: Double(numbers[1]),
                                                distance: isHike ? Double(numbers[1]) : nil)]
                for second in stride(from: 0, to: numbers[1], by: 20) {
                    run.track.append(TrackPoint(time: time + Double(second),
                                                latitude: isHike ? 38.57 + Double(second) / 111_195 : nil,
                                                longitude: isHike ? -78.29 : nil, distance: isHike ? Double(second) : nil,
                                                heartRate: numbers[2] + second % 60 / 10))
                }
                activity = run
            case "recovery": metrics.recovery.append(RecoveryTime(start: time, minutes: numbers[1]))
            case "acute": metrics.load.append(TrainingLoad(time: time, acute: numbers[1]))
            case "week":
                metrics.status.append(TrainingStatus(time: time, weeklyLoad: numbers[1], targetLoadMinimum: numbers[2],
                                                     targetLoadMaximum: numbers[3]))
            case "vo2": metrics.vo2Max.append(VO2Max(time: time, value: Double(numbers[1]), sport: numbers[2]))
            default:
                return nil
            }
        }
        return WatchReport(key: String(header[1]), isIntact: isIntact, utcOffset: offset,
                           monitoring: monitoring.totals.isEmpty ? nil : monitoring,
                           sleep: sleep.start == nil ? nil : sleep,
                           metrics: metrics == TrainingMetrics() ? nil : metrics, activity: activity)
    }

    public func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { longer.starts(with: shorter) }
}
