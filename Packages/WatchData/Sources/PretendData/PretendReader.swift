import Foundation
import WatchData

/// Reads the data of a made-up brand, for tests of what comes after reading. It is lines of text, each ended by a
/// line feed, with times in Unix seconds:
///
///     pretend <created> <utc offset>     first; together with its start a piece is known again by it
///     minute <time> <heart rate> <steps since local midnight>
///     sleep <start> <end> <score>
///     stage <start> <end> <`SleepLevel` raw value>
public struct PretendReader: WatchReader {
    public var version: Int

    public init(version: Int = 1) { self.version = version }

    /// A half written last line is left out, and the piece is not intact.
    public func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        var lines = String(decoding: bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        let isIntact = lines.removeLast().isEmpty
        let header = lines.first?.split(separator: " ") ?? []
        guard header.count == 3, header[0] == "pretend", let offset = Int(header[2]) else { return nil }

        var monitoring = Monitoring(), sleep = Sleep()
        monitoring.utcOffset = offset
        for line in lines.dropFirst() {
            let words = line.split(separator: " ")
            let numbers = words.dropFirst().compactMap { Int($0) }
            guard numbers.count == 3 else { return nil }
            let time = Date(timeIntervalSince1970: Double(numbers[0]))
            let end = Date(timeIntervalSince1970: Double(numbers[1]))
            switch words[0] {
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
            default:
                return nil
            }
        }
        return WatchReport(key: String(header[1]), isIntact: isIntact, utcOffset: offset,
                           monitoring: monitoring.totals.isEmpty ? nil : monitoring,
                           sleep: sleep.start == nil ? nil : sleep)
    }

    public func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { longer.starts(with: shorter) }
}
