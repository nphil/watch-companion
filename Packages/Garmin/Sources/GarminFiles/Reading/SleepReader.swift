import Foundation
import WatchData

struct SleepReader {
    private var result = Sleep()
    private var levels: [(end: Date, level: SleepLevel)] = []
    private var isEmpty = true

    mutating func read(_ message: FitMessage) {
        switch message.number {
        case MessageNumber.event:
            // Event 74 marks the night: type 0 it starts, type 1 it ends. The same message in other files
            // does not count as sleep data.
            guard message.integer(0) == 74, let time = message.date else { return }
            if message.integer(1) == 0 { result.start = time }
            if message.integer(1) == 1 { result.end = time }
        case MessageNumber.sleepLevel:
            guard let time = message.date, let level = message.integer(0).flatMap(SleepLevel.init) else { return }
            levels.append((time, level))
        case MessageNumber.sleepAssessment:
            result.score = SleepScore(
                overall: message.integer(6), quality: message.integer(7), duration: message.integer(4),
                recovery: message.integer(8), deep: message.integer(3), light: message.integer(5),
                rem: message.integer(9), restlessness: message.integer(10), awakeTime: message.integer(1),
                awakeningsCount: message.integer(2), combinedAwake: message.integer(0),
                interruptions: message.integer(14))
            result.awakenings = message.integer(11)
            result.averageStress = message.number(15, scale: 100)
        case MessageNumber.restlessMoments:
            result.restlessMoments = message.integer(1)
        case MessageNumber.nap:
            guard let start = message.date(0), let end = message.date(2), start <= end else { return }
            result.naps.append(Nap(
                start: start, end: end, feedback: message.integer(4), source: message.integer(6),
                isDeleted: message.integer(5) == 1))
        case MessageNumber.skinTemperature:
            result.skinTemperature = SkinTemperature(
                deviation: message.number(1), sevenDayDeviation: message.number(2), nightly: message.number(4))
        default: return
        }
        isEmpty = false
    }

    /// Each level message closes a stage: it began where the one before ended.
    func finished() -> Sleep? {
        guard !isEmpty else { return nil }
        var result = result
        let levels = levels.sorted { $0.end < $1.end }
        var previous = result.start ?? levels.first?.end
        for (end, level) in levels {
            guard let start = previous, end > start else { continue }
            if result.stages.last?.level == level, result.stages.last?.end == start {
                result.stages[result.stages.count - 1].end = end
            } else {
                result.stages.append(SleepStage(start: start, end: end, level: level))
            }
            previous = end
        }
        result.start = result.start ?? levels.first?.end
        result.end = result.end ?? levels.last?.end
        return result
    }
}
