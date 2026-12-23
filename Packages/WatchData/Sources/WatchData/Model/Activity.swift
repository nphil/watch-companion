import Foundation

public struct Sport: RawRepresentable, Hashable, Sendable {
    public var rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let generic = Sport(rawValue: 0)
    public static let running = Sport(rawValue: 1)
    public static let cycling = Sport(rawValue: 2)
    public static let fitnessEquipment = Sport(rawValue: 4)
    public static let swimming = Sport(rawValue: 5)
    public static let training = Sport(rawValue: 10)
    public static let walking = Sport(rawValue: 11)
    public static let mountaineering = Sport(rawValue: 16)
    public static let hiking = Sport(rawValue: 17)
    public static let multisport = Sport(rawValue: 18)
}

/// Heart rate zones: the upper limit of each and the time spent in it. The first is below zone 1.
public struct HeartRateZones: Equatable, Sendable {
    /// Beats per minute.
    public var upperLimits: [Int]
    /// Seconds.
    public var times: [TimeInterval]
    public var maximumHeartRate: Int?
    public var restingHeartRate: Int?
    public var thresholdHeartRate: Int?
}

/// Summary of one sport within an activity. Units: metres, seconds, metres per second, degrees Celsius.
public struct ActivitySession: Equatable, Sendable {
    public var sport: Sport?
    public var subSport: Int?
    public var name: String?
    public var start: Date?
    public var elapsedTime: TimeInterval?
    public var timerTime: TimeInterval?
    public var movingTime: TimeInterval?
    public var distance: Double?
    public var ascent: Int?
    public var descent: Int?
    public var calories: Int?
    public var averageHeartRate: Int?
    public var maximumHeartRate: Int?
    public var averageSpeed: Double?
    public var maximumSpeed: Double?
    public var averageCadence: Int?
    public var averagePower: Int?
    public var minimumTemperature: Int?
    public var averageTemperature: Int?
    public var maximumTemperature: Int?
    /// 0.0 to 5.0.
    public var aerobicTrainingEffect: Double?
    public var anaerobicTrainingEffect: Double?
    public var trainingLoad: Double?
    /// The next five are undocumented fields; meanings likely.
    public var solarIntensity: Double?
    public var bodyBatteryStart: Int?
    public var bodyBatteryEnd: Int?
    public var stressStart: Double?
    public var stressEnd: Double?
    public var heartRateZones: HeartRateZones?
}

public struct Lap: Equatable, Sendable {
    public var start: Date?
    public var elapsedTime: TimeInterval?
    public var timerTime: TimeInterval?
    public var distance: Double?
    public var calories: Int?
    public var averageHeartRate: Int?
    public var maximumHeartRate: Int?
    public var averageSpeed: Double?
    public var ascent: Int?
    public var descent: Int?
}

/// A recorded workout. Not yet checked against a file of the real watch.
public struct Activity: Equatable, Sendable {
    /// One for a normal activity, one per leg for a multisport activity.
    public var sessions: [ActivitySession] = []
    public var laps: [Lap] = []
    public var track = Track()
    /// Stretches in which the timer was stopped.
    public var pauses: [DateInterval] = []

    public init() {}
}
