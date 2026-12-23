import Foundation

public struct VO2Max: Equatable, Sendable {
    public var time: Date
    /// Millilitres per kilogram per minute.
    public var value: Double
    public var sport: Int?
    /// Years.
    public var fitnessAge: Int?
}

public struct TrainingReadiness: Equatable, Sendable {
    public var time: Date
    public var score: Int?
    /// The watch's code; the words behind it are not confirmed.
    public var level: Int?
    public var sleepScore: Int?
    /// Minutes.
    public var recoveryTime: Int?
    /// Milliseconds.
    public var weeklyHRVAverage: Double?
    public var acuteLoad: Int?
}

public struct TrainingStatus: Equatable, Sendable {
    public var time: Date
    /// The watch's code; the words behind it are not confirmed.
    public var status: Int?
    public var weeklyLoad: Int?
    public var targetLoadMinimum: Int?
    public var targetLoadMaximum: Int?
}

public struct TrainingLoad: Equatable, Sendable {
    public var time: Date
    public var acute: Int?
    public var chronic: Int?
    public var acuteChronicRatio: Double?
}

public struct RecoveryTime: Equatable, Sendable {
    public var start: Date
    public var minutes: Int
}

/// Predicted finishing times in seconds.
public struct RacePrediction: Equatable, Sendable {
    public var time: Date
    public var fiveKilometres: Int?
    public var tenKilometres: Int?
    public var halfMarathon: Int?
    public var marathon: Int?
}

public struct EnduranceScore: Equatable, Sendable {
    public var time: Date
    public var score: Int
    public var level: Int?
}

public struct HillScore: Equatable, Sendable {
    public var time: Date
    public var score: Int
    public var strength: Int?
    public var endurance: Int?
    public var level: Int?
}

public struct Acclimatization: Equatable, Sendable {
    public var time: Date
    /// How far the wearer is used to height; its unit is not confirmed.
    public var altitudeAcclimatization: Int?
    /// Metres.
    public var altitude: Int?
}

/// Minutes of sleep the watch thinks are needed.
public struct SleepNeed: Equatable, Sendable {
    public var time: Date
    public var usualMinutes: Int?
    public var tonightMinutes: Int?
}

/// Watts and beats per minute at the lactate threshold.
public struct Thresholds: Equatable, Sendable {
    public var time: Date
    public var functionalThresholdPower: Int?
    public var runningPower: Int?
    public var runningHeartRate: Int?
    public var cyclingHeartRate: Int?
}

/// Training values. Except VO2 max these come from messages Garmin does not document: the meanings are
/// likely, not proven (README).
public struct TrainingMetrics: Equatable, Sendable {
    public var vo2Max: [VO2Max] = []
    public var readiness: [TrainingReadiness] = []
    public var status: [TrainingStatus] = []
    public var load: [TrainingLoad] = []
    public var recovery: [RecoveryTime] = []
    public var racePredictions: [RacePrediction] = []
    public var endurance: [EnduranceScore] = []
    public var hill: [HillScore] = []
    public var acclimatization: [Acclimatization] = []
    public var sleepNeed: [SleepNeed] = []
    public var thresholds: [Thresholds] = []

    public init() {}
}
