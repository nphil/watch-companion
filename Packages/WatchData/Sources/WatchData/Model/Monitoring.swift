import Foundation

/// What kind of movement a total or an interval belongs to. The numbers are what the store keeps (they follow the
/// FIT profile); each brand maps its own onto them.
public struct ActivityType: RawRepresentable, Hashable, Sendable {
    public var rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let generic = ActivityType(rawValue: 0)
    public static let running = ActivityType(rawValue: 1)
    public static let cycling = ActivityType(rawValue: 2)
    public static let transition = ActivityType(rawValue: 3)
    public static let fitnessEquipment = ActivityType(rawValue: 4)
    public static let swimming = ActivityType(rawValue: 5)
    public static let walking = ActivityType(rawValue: 6)
    public static let sedentary = ActivityType(rawValue: 8)

    /// Walking and running count steps; other kinds count strokes or turns.
    public var countsSteps: Bool { self == .walking || self == .running }
}

public struct ActivityState: Equatable, Sendable {
    public var type: ActivityType
    /// 0 to 7, the watch's own scale of how hard the movement is.
    public var intensity: Int

    public init(type: ActivityType, intensity: Int) {
        self.type = type
        self.intensity = intensity
    }
}

/// Running totals since local midnight for one kind of movement, as the watch gave them.
/// A nil value was not given at that moment.
public struct ActivityTotal: Equatable, Sendable {
    public var time: Date
    public var day: LocalDay
    public var activity: ActivityType
    public var steps: Int?
    public var cycles: Double?
    /// Metres.
    public var distance: Double?
    /// Kilocalories.
    public var activeCalories: Int?
    /// Seconds.
    public var activeTime: TimeInterval?

    public init(time: Date, day: LocalDay, activity: ActivityType, steps: Int? = nil, cycles: Double? = nil,
                distance: Double? = nil, activeCalories: Int? = nil, activeTime: TimeInterval? = nil) {
        self.time = time
        self.day = day
        self.activity = activity
        self.steps = steps
        self.cycles = cycles
        self.distance = distance
        self.activeCalories = activeCalories
        self.activeTime = activeTime
    }
}

/// What was added between two totals.
public struct ActivityIncrement: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var day: LocalDay
    public var activity: ActivityType
    public var steps: Int
    public var cycles: Double
    /// The watch writes distance less often than steps, so it can cover more than `start` to `end`.
    public var distance: Double
    public var activeCalories: Int
    public var activeTime: TimeInterval

    /// Turns running totals into amounts per interval. Pass totals of all pieces of a period together: a piece
    /// starts with the totals reached so far, so increments added up piece by piece would count them again.
    /// The first total of a day counts from midnight. A total that goes down adds nothing.
    public static func between(_ totals: [ActivityTotal], utcOffset: Int) -> [ActivityIncrement] {
        // The same total comes in several messages and files. Midnight holds two: the close of one day and the
        // zeros of the next, so the day is part of what makes a total the same one.
        struct Key: Hashable {
            var time: Date
            var day: LocalDay
            var activity: ActivityType
        }
        var merged: [Key: ActivityTotal] = [:]
        for total in totals {
            let key = Key(time: total.time, day: total.day, activity: total.activity)
            guard var held = merged[key] else {
                merged[key] = total
                continue
            }
            held.steps = larger(held.steps, total.steps)
            held.cycles = larger(held.cycles, total.cycles)
            held.distance = larger(held.distance, total.distance)
            held.activeCalories = larger(held.activeCalories, total.activeCalories)
            held.activeTime = larger(held.activeTime, total.activeTime)
            merged[key] = held
        }

        var reached: [ActivityType: ActivityTotal] = [:]
        var increments: [ActivityIncrement] = []
        let ordered = merged.values.sorted {
            ($0.time, $0.day, $0.activity.rawValue) < ($1.time, $1.day, $1.activity.rawValue)
        }
        for total in ordered {
            let previous = reached[total.activity].flatMap { $0.day == total.day ? $0 : nil }
            var next = total
            next.steps = total.steps ?? previous?.steps
            next.cycles = total.cycles ?? previous?.cycles
            next.distance = total.distance ?? previous?.distance
            next.activeCalories = total.activeCalories ?? previous?.activeCalories
            next.activeTime = total.activeTime ?? previous?.activeTime
            reached[total.activity] = next

            let increment = ActivityIncrement(
                start: previous?.time ?? total.day.start(utcOffset: utcOffset), end: total.time, day: total.day,
                activity: total.activity,
                steps: max(0, (next.steps ?? 0) - (previous?.steps ?? 0)),
                cycles: max(0, (next.cycles ?? 0) - (previous?.cycles ?? 0)),
                distance: max(0, (next.distance ?? 0) - (previous?.distance ?? 0)),
                activeCalories: max(0, (next.activeCalories ?? 0) - (previous?.activeCalories ?? 0)),
                activeTime: max(0, (next.activeTime ?? 0) - (previous?.activeTime ?? 0)))
            if increment.steps > 0 || increment.cycles > 0 || increment.distance > 0 || increment.activeCalories > 0
                || increment.activeTime > 0 {
                increments.append(increment)
            }
        }
        return increments
    }

    private static func larger<Value: Comparable>(_ a: Value?, _ b: Value?) -> Value? {
        guard let a, let b else { return a ?? b }
        return max(a, b)
    }
}

public struct IntensityMinutes: Equatable, Sendable {
    public var moderate: Int
    public var vigorous: Int

    public init(moderate: Int, vigorous: Int) {
        self.moderate = moderate
        self.vigorous = vigorous
    }
}

/// Intensity minutes reached since local midnight. The watch often writes only the counter that moved; the other
/// is nil then and stands as it was.
public struct IntensityTotal: Equatable, Sendable {
    public var time: Date
    public var day: LocalDay
    public var moderate: Int?
    public var vigorous: Int?

    public init(time: Date, day: LocalDay, moderate: Int? = nil, vigorous: Int? = nil) {
        self.time = time
        self.day = day
        self.moderate = moderate
        self.vigorous = vigorous
    }
}

/// Height climbed and descended since local midnight, in metres.
public struct ClimbTotal: Equatable, Sendable {
    public var time: Date
    public var day: LocalDay
    public var ascent: Double
    public var descent: Double

    /// A floor is 3.048 metres.
    public var floorsClimbed: Int { Int(ascent / 3.048) }

    public init(time: Date, day: LocalDay, ascent: Double, descent: Double) {
        self.time = time
        self.day = day
        self.ascent = ascent
        self.descent = descent
    }
}

public struct BloodOxygen: Equatable, Sendable {
    public var percent: Int
    /// The watch's own measure; its scale is not known.
    public var confidence: Int?
    /// 1 asked for, 2 continuous, 3 periodic.
    public var mode: Int?

    public init(percent: Int, confidence: Int? = nil, mode: Int? = nil) {
        self.percent = percent
        self.confidence = confidence
        self.mode = mode
    }
}

public struct RestingHeartRate: Equatable, Sendable {
    public var time: Date
    /// Average over the last days, beats per minute.
    public var average: Int?
    /// Of the current day, beats per minute.
    public var today: Int?

    public init(time: Date, average: Int? = nil, today: Int? = nil) {
        self.time = time
        self.average = average
        self.today = today
    }
}

/// All-day data. Heart rate in beats per minute, stress and Body Battery 0 to 100.
public struct Monitoring: Equatable, Sendable {
    public var utcOffset = 0
    public var heartRate: [Sample<Int>] = []
    public var stress: [Sample<Int>] = []
    public var bodyBattery: [Sample<Int>] = []
    /// Breaths per minute.
    public var breathing: [Sample<Double>] = []
    public var bloodOxygen: [Sample<BloodOxygen>] = []
    public var activityStates: [Sample<ActivityState>] = []
    public var totals: [ActivityTotal] = []
    /// Minutes added in the interval that ends at each sample.
    public var intensityMinutes: [Sample<IntensityMinutes>] = []
    public var intensityTotals: [IntensityTotal] = []
    public var climbTotals: [ClimbTotal] = []
    /// Metres above sea level.
    public var altitude: [Sample<Double>] = []
    public var restingHeartRate: [RestingHeartRate] = []
    /// Kilocalories a day burned at rest.
    public var restingEnergyPerDay: Int?
    public var stepGoal: Int?

    public init() {}

    /// Increments of this report alone. See `ActivityIncrement.between` for several.
    public var increments: [ActivityIncrement] { ActivityIncrement.between(totals, utcOffset: utcOffset) }
}
