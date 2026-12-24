import Foundation

/// The numbers are what the store keeps (they follow the FIT profile); each brand maps its own onto them.
public struct Sport: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let generic = Sport(rawValue: 0)
    public static let running = Sport(rawValue: 1)
    public static let cycling = Sport(rawValue: 2)
    public static let fitnessEquipment = Sport(rawValue: 4)
    public static let swimming = Sport(rawValue: 5)
    public static let training = Sport(rawValue: 10)
    public static let walking = Sport(rawValue: 11)
    public static let rowing = Sport(rawValue: 15)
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

    public init(upperLimits: [Int], times: [TimeInterval], maximumHeartRate: Int? = nil, restingHeartRate: Int? = nil,
                thresholdHeartRate: Int? = nil) {
        self.upperLimits = upperLimits
        self.times = times
        self.maximumHeartRate = maximumHeartRate
        self.restingHeartRate = restingHeartRate
        self.thresholdHeartRate = thresholdHeartRate
    }
}

/// Summary of one sport within an activity. Units: metres, seconds, metres per second, degrees Celsius.
public struct ActivitySession: Equatable, Sendable {
    public var sport: Sport?
    /// The brand's own finer kind.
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
    /// The next five are likely, not proven.
    public var solarIntensity: Double?
    public var bodyBatteryStart: Int?
    public var bodyBatteryEnd: Int?
    public var stressStart: Double?
    public var stressEnd: Double?
    public var heartRateZones: HeartRateZones?

    public init(sport: Sport? = nil, subSport: Int? = nil, name: String? = nil, start: Date? = nil,
                elapsedTime: TimeInterval? = nil, timerTime: TimeInterval? = nil, movingTime: TimeInterval? = nil,
                distance: Double? = nil, ascent: Int? = nil, descent: Int? = nil, calories: Int? = nil,
                averageHeartRate: Int? = nil, maximumHeartRate: Int? = nil, averageSpeed: Double? = nil,
                maximumSpeed: Double? = nil, averageCadence: Int? = nil, averagePower: Int? = nil,
                minimumTemperature: Int? = nil, averageTemperature: Int? = nil, maximumTemperature: Int? = nil,
                aerobicTrainingEffect: Double? = nil, anaerobicTrainingEffect: Double? = nil,
                trainingLoad: Double? = nil, solarIntensity: Double? = nil, bodyBatteryStart: Int? = nil,
                bodyBatteryEnd: Int? = nil, stressStart: Double? = nil, stressEnd: Double? = nil,
                heartRateZones: HeartRateZones? = nil) {
        self.sport = sport
        self.subSport = subSport
        self.name = name
        self.start = start
        self.elapsedTime = elapsedTime
        self.timerTime = timerTime
        self.movingTime = movingTime
        self.distance = distance
        self.ascent = ascent
        self.descent = descent
        self.calories = calories
        self.averageHeartRate = averageHeartRate
        self.maximumHeartRate = maximumHeartRate
        self.averageSpeed = averageSpeed
        self.maximumSpeed = maximumSpeed
        self.averageCadence = averageCadence
        self.averagePower = averagePower
        self.minimumTemperature = minimumTemperature
        self.averageTemperature = averageTemperature
        self.maximumTemperature = maximumTemperature
        self.aerobicTrainingEffect = aerobicTrainingEffect
        self.anaerobicTrainingEffect = anaerobicTrainingEffect
        self.trainingLoad = trainingLoad
        self.solarIntensity = solarIntensity
        self.bodyBatteryStart = bodyBatteryStart
        self.bodyBatteryEnd = bodyBatteryEnd
        self.stressStart = stressStart
        self.stressEnd = stressEnd
        self.heartRateZones = heartRateZones
    }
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

    public init(start: Date? = nil, elapsedTime: TimeInterval? = nil, timerTime: TimeInterval? = nil,
                distance: Double? = nil, calories: Int? = nil, averageHeartRate: Int? = nil,
                maximumHeartRate: Int? = nil, averageSpeed: Double? = nil, ascent: Int? = nil, descent: Int? = nil) {
        self.start = start
        self.elapsedTime = elapsedTime
        self.timerTime = timerTime
        self.distance = distance
        self.calories = calories
        self.averageHeartRate = averageHeartRate
        self.maximumHeartRate = maximumHeartRate
        self.averageSpeed = averageSpeed
        self.ascent = ascent
        self.descent = descent
    }
}

/// A recorded workout.
public struct Activity: Equatable, Sendable {
    /// One for a normal activity, one per leg for a multisport activity.
    public var sessions: [ActivitySession] = []
    public var laps: [Lap] = []
    public var track = Track()
    /// Stretches in which the timer was stopped.
    public var pauses: [DateInterval] = []

    public init() {}
}
