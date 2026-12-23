import Foundation
import WatchData
import WatchStore

public struct SleepNight: Equatable, Sendable {
    public var slept: NightOfDay.Slept
    public var lowestHeart: Int?
    public var variability: Int?
    public var breathing: Double?
    public var oxygen: Double?
    /// Heart rate through the night, one value for each `heartStep` minutes from its start.
    public var heart: [Float]
    public static let heartStep = 5.0

    public func heart(at minute: Double) -> Int? {
        guard !heart.isEmpty else { return nil }
        let i = min(max(Int((minute - slept.start) / Self.heartStep), 0), heart.count - 1)
        // The nearest one that was read.
        for away in 0..<4 {
            for j in [i - away, i + away] where heart.indices.contains(j) && !heart[j].isNaN { return Int(heart[j].rounded()) }
        }
        return nil
    }

    public func stage(at minute: Double) -> SleepStage? {
        (slept.stages.last { $0.start <= minute } ?? slept.stages.first)?.kind
    }
}

public struct SleepPage: Equatable, Sendable {
    public struct Day: Equatable, Sendable, Identifiable {
        public var day: Int
        public var night: SleepNight?
        public var notWorn: ClosedRange<Double>?
        public var id: Int { day }
    }

    /// Seven days, the oldest first.
    public var days: [Day]
    /// Minutes of each stage in the person's usual night; nil while too little is known.
    public var usual: [SleepStage: Double]?
}

extension Pages {
    public func sleep(upTo day: Int, ring: Ring) throws -> SleepPage {
        let range = day - 6..<day + 1
        let offsets = try offsets(days: range)
        let days = try range.map { day in
            var result = SleepPage.Day(day: day)
            if let night = try night(on: day) {
                let slept = Self.slept(night, offsets)
                let count = Int(((slept.end - slept.start) / SleepNight.heartStep).rounded(.up))
                var sums = [(sum: Float, count: Float)](repeating: (0, 0), count: max(count, 1))
                for point in try store.samples(.heartRate, from: night.start, to: night.end) {
                    let i = min(Int(Double(point.time - night.start) / 60 / SleepNight.heartStep), sums.count - 1)
                    sums[i] = (sums[i].sum + Float(point.value), sums[i].count + 1)
                }
                result.night = SleepNight(
                    slept: slept, lowestHeart: night.minimumHeartRate, variability: night.hrv,
                    breathing: night.averageRespiration, oxygen: night.averageSpO2,
                    heart: sums.map { $0.count == 0 ? .nan : $0.sum / $0.count })
            } else if case .notWorn(let from, let to) = ring.night(of: day) {
                result.notWorn = from...to
            }
            return result
        }
        let before = try (day - Self.usualDays..<day).compactMap { try night(on: $0).map { Self.slept($0, offsets) } }
        var usual: [SleepStage: Double]?
        if before.count >= 14 {
            usual = Dictionary(uniqueKeysWithValues: SleepStage.allCases.map { stage in
                let lengths = before.map { $0.minutes(stage) }.sorted()
                return (stage, lengths[lengths.count / 2])
            })
        }
        return SleepPage(days: days, usual: usual)
    }
}
