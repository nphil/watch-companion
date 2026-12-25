import Foundation
import WatchData
import WatchStore

/// One switch of the Apple Health page, in the order shown. Energy score and stress have no place there.
public enum HealthKind: String, CaseIterable, Codable, Sendable {
    case heartRate, hrv, sleep, steps, distance, energy, workouts, bloodOxygen, breathing

    public var name: String {
        switch self {
        case .heartRate: "Heart rate"
        case .hrv: "HRV"
        case .sleep: "Sleep"
        case .steps: "Steps, floors"
        case .distance: "Distance"
        case .energy: "Calories"
        case .workouts: "Activities"
        case .bloodOxygen: "Blood oxygen"
        case .breathing: "Breathing"
        }
    }

    /// The words of `WatchStore.capabilities` that mean there is something to write.
    private var sources: [String] {
        switch self {
        case .heartRate: ["heart_rate", "resting_hr"]
        case .hrv: ["hrv"]
        case .sleep: ["sleep"]
        case .steps: ["steps_day", "floors_day"]
        case .distance: ["distance_day"]
        case .energy: ["active_kcal_day", "total_kcal"]
        case .workouts: ["activities"]
        case .bloodOxygen: ["spo2"]
        case .breathing: ["respiration"]
        }
    }

    /// The kinds a watch has data for, in the order shown.
    public static func available(in capabilities: Set<String>) -> [HealthKind] {
        allCases.filter { $0.sources.contains(where: capabilities.contains) }
    }
}

/// A number Health holds over a stretch of time: beats or breaths a minute, milliseconds, percent, a count, metres
/// or kilocalories.
public enum HealthQuantity: String, CaseIterable, Codable, Sendable {
    case heartRate, restingHeartRate, hrv, breathing, bloodOxygen, steps, floors, distance, activeEnergy, restingEnergy
}

// Times are whole UTC seconds since 1970. An `id` stays the same however often an item is computed, and a larger
// `version` replaces a smaller one.

public struct HealthSample: Equatable, Sendable {
    public var id: String
    public var version: Int
    public var quantity: HealthQuantity
    public var start: Int
    public var end: Int
    public var value: Double
}

public enum HealthStage: Int, Sendable {
    /// `asleep`: asleep, stage unknown.
    case asleep, awake, light, deep, rem
}

public struct HealthSleep: Equatable, Sendable {
    public var id: String
    public var version: Int
    public var stage: HealthStage
    public var start: Int
    public var end: Int
}

public struct HealthWorkout: Equatable, Sendable {
    public var id: String
    public var version: Int
    /// The name of the FIT profile.
    public var sport: String
    /// What the watch or the person calls it.
    public var name: String?
    public var start: Int
    public var end: Int
    /// Metres.
    public var distance: Double?
    /// Kilocalories, without the resting energy, which the day already has.
    public var activeEnergy: Double?
    public var heartRate: [Point]
    /// Every point has coordinates.
    public var route: [TrackPoint]
    public var pauses: [DateInterval]
    public var laps: [DateInterval]
}

/// Only what this app wrote can be deleted.
public enum HealthDeletion: Equatable, Sendable {
    case samples([String], HealthQuantity)
    case sleep([String])
    /// A workout with all that was written under its ID.
    case workout(String)
    /// Every sample of a quantity that starts in `from..<to`.
    case span(HealthQuantity, from: Int, to: Int)
}

public enum HealthItem: Equatable, Sendable {
    case sample(HealthSample)
    case sleep(HealthSleep)
    case workout(HealthWorkout)
    case deletion(HealthDeletion)
}

/// The watch, as Health notes where data comes from. No serial number.
public struct HealthDevice: Equatable, Sendable {
    public var name: String?
    public var software: String?
}

public enum HealthPermission: Sendable {
    case allowed, refused, unasked
}

/// Health, as far as the app uses it.
public protocol HealthWriting: Sendable {
    /// Without bothering anyone.
    func permission(for kind: HealthKind) async -> HealthPermission
    /// Shows iOS's sheet, once for every kind: one sheet, not one for each switch.
    func ask() async
    /// Deletes first, then saves; returns only once everything is in Health. A workout replaces all that was
    /// written under its ID. Throws when not: it is tried again later.
    func write(_ items: [HealthItem], from device: HealthDevice) async throws
}
