import WatchData

/// Everything else the watch wrote down about an activity; nil where it did not.
public struct ActivityFacts: Equatable, Sendable {
    /// Seconds moving, and from start to end.
    public var moving: Double?, whole: Double?
    /// Metres.
    public var climb: Int?, descent: Int?
    /// Metres a second.
    public var averageSpeed: Double?, bestSpeed: Double?
    public var averageHeart: Int?, highestHeart: Int?
    public var calories: Int?
    /// Turns a minute as the watch counts them: one foot of a runner.
    public var cadence: Int?
    public var power: Int?
    /// Degrees Celsius.
    public var temperatures: ClosedRange<Int>?
    public var aerobic: Double?, anaerobic: Double?
    public var load: Double?
    /// Body energy before and after.
    public var energyBefore: Int?, energyAfter: Int?
    /// Percent.
    public var solar: Double?

    /// Seconds stood still, and how often for 3 minutes or more.
    public var stopped: Double?, breaks: Int?
    /// Metres above the sea.
    public var highest: Double?, lowest: Double?
    public var longestClimb: Climb?

    public init() {}

    init(_ sessions: [ActivitySession], row: ActivityRow) {
        calories = row.calories
        (averageHeart, highestHeart, climb) = (row.averageHeart, row.highestHeart, row.climb)
        averageSpeed = row.distance.flatMap { row.length > 0 ? $0 / (row.length * 60) : nil }
        guard let first = sessions.first else { return }
        moving = first.movingTime ?? first.timerTime
        whole = first.elapsedTime
        descent = first.descent
        averageSpeed = first.averageSpeed.flatMap { $0 > 0 ? $0 : nil } ?? averageSpeed
        bestSpeed = first.maximumSpeed.flatMap { $0 > 0 ? $0 : nil }
        cadence = first.averageCadence.flatMap { $0 > 0 ? $0 : nil }
        power = first.averagePower.flatMap { $0 > 0 ? $0 : nil }
        if let low = first.minimumTemperature ?? first.averageTemperature,
           let high = first.maximumTemperature ?? first.averageTemperature, low <= high {
            temperatures = low...high
        }
        aerobic = first.aerobicTrainingEffect.flatMap { $0 > 0 ? $0 : nil }
        anaerobic = first.anaerobicTrainingEffect.flatMap { $0 > 0 ? $0 : nil }
        load = first.trainingLoad.flatMap { $0 > 0 ? $0 : nil }
        (energyBefore, energyAfter) = (first.bodyBatteryStart, first.bodyBatteryEnd)
        solar = first.solarIntensity.flatMap { $0 > 0 ? $0 : nil }
    }
}
