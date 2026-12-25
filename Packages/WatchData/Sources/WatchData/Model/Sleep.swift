import Foundation

public enum SleepLevel: Int, Sendable {
    case unmeasurable = 0, awake, light, deep, rem
}

public struct SleepStage: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var level: SleepLevel

    public init(start: Date, end: Date, level: SleepLevel) {
        self.start = start
        self.end = end
        self.level = level
    }
}

/// The night's score and its parts, each 0 to 100.
public struct SleepScore: Equatable, Sendable, Codable {
    public var overall: Int?
    public var quality: Int?
    public var duration: Int?
    public var recovery: Int?
    public var deep: Int?
    public var light: Int?
    public var rem: Int?
    public var restlessness: Int?
    public var awakeTime: Int?
    public var awakeningsCount: Int?
    public var combinedAwake: Int?
    public var interruptions: Int?

    public init(overall: Int? = nil, quality: Int? = nil, duration: Int? = nil, recovery: Int? = nil, deep: Int? = nil,
                light: Int? = nil, rem: Int? = nil, restlessness: Int? = nil, awakeTime: Int? = nil,
                awakeningsCount: Int? = nil, combinedAwake: Int? = nil, interruptions: Int? = nil) {
        self.overall = overall
        self.quality = quality
        self.duration = duration
        self.recovery = recovery
        self.deep = deep
        self.light = light
        self.rem = rem
        self.restlessness = restlessness
        self.awakeTime = awakeTime
        self.awakeningsCount = awakeningsCount
        self.combinedAwake = combinedAwake
        self.interruptions = interruptions
    }
}

public struct Nap: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var feedback: Int?
    public var source: Int?
    public var isDeleted: Bool

    public init(start: Date, end: Date, feedback: Int? = nil, source: Int? = nil, isDeleted: Bool) {
        self.start = start
        self.end = end
        self.feedback = feedback
        self.source = source
        self.isDeleted = isDeleted
    }
}

/// Degrees Celsius away from the wearer's own normal, and the night's value.
public struct SkinTemperature: Equatable, Sendable {
    public var deviation: Double?
    public var sevenDayDeviation: Double?
    public var nightly: Double?

    public init(deviation: Double? = nil, sevenDayDeviation: Double? = nil, nightly: Double? = nil) {
        self.deviation = deviation
        self.sevenDayDeviation = sevenDayDeviation
        self.nightly = nightly
    }
}

/// Averages over one stretch of time, taken from all-day data.
public struct SleepAverages: Equatable, Sendable {
    public var heartRate: Double?
    public var breathing: Double?
    public var bloodOxygen: Double?
    public var stress: Double?
}

/// One night.
public struct Sleep: Equatable, Sendable {
    public var start: Date?
    public var end: Date?
    public var stages: [SleepStage] = []
    public var score: SleepScore?
    public var awakenings: Int?
    public var averageStress: Double?
    public var restlessMoments: Int?
    public var naps: [Nap] = []
    public var skinTemperature: SkinTemperature?

    public init() {}

    public func duration(of level: SleepLevel) -> TimeInterval {
        stages.reduce(0) { $1.level == level ? $0 + $1.end.timeIntervalSince($1.start) : $0 }
    }

    /// Averages of the all-day samples that fall into this night.
    public func averages(of monitoring: Monitoring) -> SleepAverages? {
        guard let start, let end, start <= end else { return nil }
        func average<Value>(_ samples: [Sample<Value>], _ value: (Value) -> Double) -> Double? {
            var sum = 0.0, count = 0
            for sample in samples where sample.time >= start && sample.time <= end {
                sum += value(sample.value)
                count += 1
            }
            return count == 0 ? nil : sum / Double(count)
        }
        return SleepAverages(
            heartRate: average(monitoring.heartRate, Double.init),
            breathing: average(monitoring.breathing) { $0 },
            bloodOxygen: average(monitoring.bloodOxygen) { Double($0.percent) },
            stress: average(monitoring.stress, Double.init))
    }
}
