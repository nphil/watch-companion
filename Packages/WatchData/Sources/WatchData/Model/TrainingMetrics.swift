import Foundation

public struct VO2Max: Equatable, Sendable {
    public var time: Date
    /// Millilitres per kilogram per minute.
    public var value: Double
    public var sport: Int?
    /// Years.
    public var fitnessAge: Int?

    public init(time: Date, value: Double, sport: Int? = nil, fitnessAge: Int? = nil) {
        self.time = time
        self.value = value
        self.sport = sport
        self.fitnessAge = fitnessAge
    }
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

    public init(time: Date, score: Int? = nil, level: Int? = nil, sleepScore: Int? = nil, recoveryTime: Int? = nil,
                weeklyHRVAverage: Double? = nil, acuteLoad: Int? = nil) {
        self.time = time
        self.score = score
        self.level = level
        self.sleepScore = sleepScore
        self.recoveryTime = recoveryTime
        self.weeklyHRVAverage = weeklyHRVAverage
        self.acuteLoad = acuteLoad
    }
}

public struct TrainingStatus: Equatable, Sendable {
    public var time: Date
    /// The watch's code; the words behind it are not confirmed.
    public var status: Int?
    public var weeklyLoad: Int?
    public var targetLoadMinimum: Int?
    public var targetLoadMaximum: Int?

    public init(time: Date, status: Int? = nil, weeklyLoad: Int? = nil, targetLoadMinimum: Int? = nil,
                targetLoadMaximum: Int? = nil) {
        self.time = time
        self.status = status
        self.weeklyLoad = weeklyLoad
        self.targetLoadMinimum = targetLoadMinimum
        self.targetLoadMaximum = targetLoadMaximum
    }
}

public struct TrainingLoad: Equatable, Sendable {
    public var time: Date
    public var acute: Int?
    public var chronic: Int?
    public var acuteChronicRatio: Double?

    public init(time: Date, acute: Int? = nil, chronic: Int? = nil, acuteChronicRatio: Double? = nil) {
        self.time = time
        self.acute = acute
        self.chronic = chronic
        self.acuteChronicRatio = acuteChronicRatio
    }
}

public struct RecoveryTime: Equatable, Sendable {
    public var start: Date
    public var minutes: Int

    public init(start: Date, minutes: Int) {
        self.start = start
        self.minutes = minutes
    }
}

/// Predicted finishing times in seconds.
public struct RacePrediction: Equatable, Sendable {
    public var time: Date
    public var fiveKilometres: Int?
    public var tenKilometres: Int?
    public var halfMarathon: Int?
    public var marathon: Int?

    public init(time: Date, fiveKilometres: Int? = nil, tenKilometres: Int? = nil, halfMarathon: Int? = nil,
                marathon: Int? = nil) {
        self.time = time
        self.fiveKilometres = fiveKilometres
        self.tenKilometres = tenKilometres
        self.halfMarathon = halfMarathon
        self.marathon = marathon
    }
}

public struct EnduranceScore: Equatable, Sendable {
    public var time: Date
    public var score: Int
    public var level: Int?

    public init(time: Date, score: Int, level: Int? = nil) {
        self.time = time
        self.score = score
        self.level = level
    }
}

public struct HillScore: Equatable, Sendable {
    public var time: Date
    public var score: Int
    public var strength: Int?
    public var endurance: Int?
    public var level: Int?

    public init(time: Date, score: Int, strength: Int? = nil, endurance: Int? = nil, level: Int? = nil) {
        self.time = time
        self.score = score
        self.strength = strength
        self.endurance = endurance
        self.level = level
    }
}

public struct Acclimatization: Equatable, Sendable {
    public var time: Date
    /// How far the wearer is used to height; its unit is not confirmed.
    public var altitudeAcclimatization: Int?
    /// Metres.
    public var altitude: Int?

    public init(time: Date, altitudeAcclimatization: Int? = nil, altitude: Int? = nil) {
        self.time = time
        self.altitudeAcclimatization = altitudeAcclimatization
        self.altitude = altitude
    }
}

/// Minutes of sleep the watch thinks are needed.
public struct SleepNeed: Equatable, Sendable {
    public var time: Date
    public var usualMinutes: Int?
    public var tonightMinutes: Int?

    public init(time: Date, usualMinutes: Int? = nil, tonightMinutes: Int? = nil) {
        self.time = time
        self.usualMinutes = usualMinutes
        self.tonightMinutes = tonightMinutes
    }
}

/// Watts and beats per minute at the lactate threshold.
public struct Thresholds: Equatable, Sendable {
    public var time: Date
    public var functionalThresholdPower: Int?
    public var runningPower: Int?
    public var runningHeartRate: Int?
    public var cyclingHeartRate: Int?

    public init(time: Date, functionalThresholdPower: Int? = nil, runningPower: Int? = nil,
                runningHeartRate: Int? = nil, cyclingHeartRate: Int? = nil) {
        self.time = time
        self.functionalThresholdPower = functionalThresholdPower
        self.runningPower = runningPower
        self.runningHeartRate = runningHeartRate
        self.cyclingHeartRate = cyclingHeartRate
    }
}

/// Training values. How sure the reading of each is, the brand's README says.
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
