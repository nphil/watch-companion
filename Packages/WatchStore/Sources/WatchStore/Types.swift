import Foundation
import WatchData

/// A series with at most one value per second. Stored as the number, sent as `name`.
public enum Metric: Int, CaseIterable, Sendable {
    case heartRate = 1, stress, bodyBattery, respiration, spo2, solar, battery
    case steps, floors, activeCalories, intensityMinutes, distance
    /// The watch's UTC offset in minutes; kept only next to day totals.
    case utcOffset

    /// The name Home Assistant knows.
    public var name: String {
        switch self {
        case .heartRate: "heart_rate"
        case .stress: "stress"
        case .bodyBattery: "body_battery"
        case .respiration: "respiration"
        case .spo2: "spo2"
        case .solar: "solar_intensity"
        case .battery: "battery"
        case .steps: "steps_day"
        case .floors: "floors_day"
        case .activeCalories: "active_kcal_day"
        case .intensityMinutes: "intensity_min_day"
        case .distance: "distance_day"
        case .utcOffset: "tz_offset_min"
        }
    }

    /// A running total since the watch's local midnight.
    public var isDayTotal: Bool {
        switch self {
        case .steps, .floors, .activeCalories, .intensityMinutes, .distance: true
        default: false
        }
    }
}

/// One stored value. `time` is whole UTC seconds since 1970.
public struct Point: Equatable, Sendable {
    public var time: Int
    public var value: Double

    public init(time: Int, value: Double) {
        self.time = time
        self.value = value
    }
}

/// A slice of a time range, reduced to what a chart draws.
public struct Bucket: Equatable, Sendable {
    public var start: Int
    public var lowest: Double
    public var average: Double
    public var highest: Double
    public var count: Int
}

/// What is known about one local day. `steps` and friends are the totals reached so far.
public struct DayRecord: Equatable, Sendable {
    public var day: LocalDay
    /// Local time minus UTC in seconds.
    public var utcOffset: Int
    /// The newest moment the values come from, UTC seconds.
    public var asOf: Int
    public var steps: Int?
    /// Metres.
    public var distance: Double?
    public var activeCalories: Int?
    /// Resting energy of the part of the day that passed, plus the active calories.
    public var totalCalories: Int?
    public var floors: Int?
    /// Moderate minutes plus twice the vigorous ones, as the watch counts them.
    public var intensityMinutes: Int?
    public var restingHeartRate: Int?
    public var stepGoal: Int?
    public var hrv: HRV?

    public struct HRV: Equatable, Sendable {
        /// Milliseconds.
        public var lastNight: Int?
        public var weeklyAverage: Int?
        public var baselineLow: Int?
        public var baselineHigh: Int?
        public var status: HRVStatus?

        public init(lastNight: Int? = nil, weeklyAverage: Int? = nil, baselineLow: Int? = nil, baselineHigh: Int? = nil,
                    status: HRVStatus? = nil) {
            (self.lastNight, self.weeklyAverage, self.status) = (lastNight, weeklyAverage, status)
            (self.baselineLow, self.baselineHigh) = (baselineLow, baselineHigh)
        }
    }
}

/// One night or nap, with what the all-day data says about that stretch of time.
public struct Night: Equatable, Sendable, Codable {
    public struct Stage: Equatable, Sendable, Codable {
        public var start: Int
        public var end: Int
        /// `SleepLevel.rawValue`.
        public var level: Int

        public var sleepLevel: SleepLevel { SleepLevel(rawValue: level) ?? .unmeasurable }
    }

    public var id: String
    public var isNap: Bool
    public var start: Int
    public var end: Int
    /// Local time minus UTC in seconds.
    public var utcOffset: Int
    public var score: Int?
    /// What the score is made of, as far as the watch says.
    public var parts: SleepScore?
    public var stages: [Stage] = []
    public var awakenings: Int?
    public var restlessMoments: Int?
    public var averageHeartRate: Double?
    public var minimumHeartRate: Int?
    public var averageStress: Double?
    public var averageRespiration: Double?
    public var averageSpO2: Double?
    /// Milliseconds.
    public var hrv: Int?
    public var bodyBatteryStart: Int?
    public var bodyBatteryEnd: Int?
    /// Degrees Celsius away from the wearer's own normal.
    public var skinTemperatureDeviation: Double?
    /// When this record last changed, UTC seconds.
    public var updated = 0

    /// The local day it ended on.
    public var day: LocalDay { LocalDay(Date(timeIntervalSince1970: TimeInterval(end - 1)), utcOffset: utcOffset) }

    public func minutes(of level: SleepLevel) -> Int {
        stages.reduce(0) { $1.level == level.rawValue ? $0 + $1.end - $1.start : $0 } / 60
    }

    /// Time asleep; without stages the whole stretch.
    public var asleepMinutes: Int {
        stages.isEmpty ? (end - start) / 60 : minutes(of: .light) + minutes(of: .deep) + minutes(of: .rem)
    }
}

/// The stages of a night in one piece of data: as objects, they take ten times as long to read as the rest of the night.
/// The compiler's own coding of `Night` uses these two.
extension KeyedEncodingContainer {
    mutating func encode(_ stages: [Night.Stage], forKey key: Key) throws {
        var data = Data(capacity: stages.count * 24)
        for number in stages.lazy.flatMap({ [$0.start, $0.end, $0.level] }) {
            withUnsafeBytes(of: Int64(number).littleEndian) { data.append(contentsOf: $0) }
        }
        try encode(data, forKey: key)
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: [Night.Stage].Type, forKey key: Key) throws -> [Night.Stage] {
        if let data = try? decode(Data.self, forKey: key) {
            return data.withUnsafeBytes { bytes in
                func number(_ at: Int) -> Int { Int(Int64(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: Int64.self))) }
                return stride(from: 0, to: bytes.count - 23, by: 24).map {
                    Night.Stage(start: number($0), end: number($0 + 8), level: number($0 + 16))
                }
            }
        }
        // Nights of older versions.
        var list = try nestedUnkeyedContainer(forKey: key), stages: [Night.Stage] = []
        while !list.isAtEnd { stages.append(try list.decode(Night.Stage.self)) }
        return stages
    }
}

/// The summary of one recorded workout; its track comes from `WatchStore.track`.
public struct ActivitySummary: Equatable, Sendable, Codable {
    public var id: String
    public var sport: String
    public var subSport: Int?
    public var name: String?
    public var start: Int
    /// Seconds with the timer running.
    public var duration: Int
    /// Metres.
    public var distance: Double?
    public var calories: Int?
    public var averageHeartRate: Int?
    public var maximumHeartRate: Int?
    public var ascent: Int?
    public var descent: Int?
}

/// A file of the watch as the store holds it.
public struct StoredFile: Equatable, Sendable {
    public var key: String
    public var size: Int
    public var isDamaged: Bool
    /// The reader's version the file was last read with.
    public var readerVersion: Int
    public var imported: Int
}

public enum ImportResult: Equatable, Sendable {
    case added, updated, unchanged
}

/// The newest recovery time the watch gave. It may have ended.
public struct Recovery: Equatable, Sendable {
    /// UTC seconds.
    public var measured: Int
    /// How long it was when measured.
    public var minutes: Int
    /// UTC seconds.
    public var end: Int { measured + minutes * 60 }
}

/// The training load of one local week, Monday to Sunday: the last value the watch gave in it.
public struct WeekLoad: Equatable, Sendable {
    /// Its Monday.
    public var week: LocalDay
    public var load: Int
    /// The band the watch calls optimal, if it said one.
    public var optimal: ClosedRange<Int>?

    public init(week: LocalDay, load: Int, optimal: ClosedRange<Int>? = nil) {
        (self.week, self.load, self.optimal) = (week, load, optimal)
    }
}

/// A day value that has a usual range.
public enum DayValue: String, Sendable {
    case steps, distance, activeCalories, totalCalories, floors, intensityMinutes, restingHeartRate, hrvLastNight
    case sleepMinutes, sleepScore
}

/// Where data goes. Each has its own position in the changes.
public enum Destination: String, Sendable {
    case homeAssistant, health
}

/// Something that changed. A larger `number` changed later.
public struct Change: Equatable, Sendable {
    public enum Item: Equatable, Sendable {
        /// One hour of one metric; `hour` counts hours since 1970.
        case samples(Metric, hour: Int)
        case day(LocalDay)
        case night(String)
        /// Also one that is gone: `activity(id:)` is nil then.
        case activity(String)
    }

    public var number: Int
    public var item: Item
}

/// One stored hour of one metric.
public struct Chunk: Equatable, Sendable {
    public var metric: Metric
    public var hour: Int
    public var points: [Point]
    /// The change number of the last time a sample vanished from this hour, 0 if never.
    public var removedAt: Int
}
