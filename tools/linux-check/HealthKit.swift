@_exported import Foundation
import CoreLocation

public let HKMetadataKeySyncIdentifier = "HKMetadataKeySyncIdentifier"
public let HKMetadataKeySyncVersion = "HKMetadataKeySyncVersion"
public let HKMetadataKeyExternalUUID = "HKExternalUUID"
public let HKMetadataKeyWorkoutBrandName = "HKWorkoutBrandName"

public struct HKQuantityTypeIdentifier: Sendable {
    public static let heartRate = Self(), restingHeartRate = Self(), heartRateVariabilityRMSSD = Self()
    public static let respiratoryRate = Self(), oxygenSaturation = Self(), stepCount = Self()
    public static let flightsClimbed = Self(), distanceWalkingRunning = Self(), distanceCycling = Self()
    public static let distanceSwimming = Self(), activeEnergyBurned = Self(), basalEnergyBurned = Self()
}
public struct HKCategoryTypeIdentifier: Sendable {
    public static let sleepAnalysis = Self()
}
public enum HKCategoryValueSleepAnalysis: Int, Sendable {
    case inBed, asleepUnspecified, awake, asleepCore, asleepDeep, asleepREM
}

open class HKObjectType: NSObject, @unchecked Sendable {
    public static func workoutType() -> HKWorkoutType { HKWorkoutType() }
}
open class HKSampleType: HKObjectType, @unchecked Sendable {
    open var isMaximumDurationRestricted: Bool { false }
    open var maximumAllowedDuration: TimeInterval { 0 }
    open var isMinimumDurationRestricted: Bool { false }
    open var minimumAllowedDuration: TimeInterval { 0 }
}
open class HKQuantityType: HKSampleType, @unchecked Sendable {
    public convenience init(_ identifier: HKQuantityTypeIdentifier) { self.init() }
}
open class HKCategoryType: HKSampleType, @unchecked Sendable {
    public convenience init(_ identifier: HKCategoryTypeIdentifier) { self.init() }
}
open class HKWorkoutType: HKSampleType, @unchecked Sendable {}
open class HKSeriesType: HKSampleType, @unchecked Sendable {
    public static func workoutRoute() -> HKSeriesType { HKSeriesType() }
}

open class HKUnit: NSObject, @unchecked Sendable {
    public static func count() -> HKUnit { HKUnit() }
    public static func minute() -> HKUnit { HKUnit() }
    public static func meter() -> HKUnit { HKUnit() }
    public static func kilocalorie() -> HKUnit { HKUnit() }
    public static func percent() -> HKUnit { HKUnit() }
    public static func secondUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit() }
    open func unitDivided(by unit: HKUnit) -> HKUnit { self }
}
public enum HKMetricPrefix: Int, Sendable { case milli }
open class HKQuantity: NSObject, @unchecked Sendable {
    public init(unit: HKUnit, doubleValue: Double) {}
}

open class HKDevice: NSObject, @unchecked Sendable {
    public init(name: String?, manufacturer: String?, model: String?, hardwareVersion: String?,
                firmwareVersion: String?, softwareVersion: String?, localIdentifier: String?,
                udiDeviceIdentifier: String?) {}
}
open class HKObject: NSObject, @unchecked Sendable {}
open class HKSample: HKObject, @unchecked Sendable {}
open class HKQuantitySample: HKSample, @unchecked Sendable {
    public init(type: HKQuantityType, quantity: HKQuantity, start: Date, end: Date, device: HKDevice?,
                metadata: [String: Any]?) {}
}
open class HKCategorySample: HKSample, @unchecked Sendable {
    public init(type: HKCategoryType, value: Int, start: Date, end: Date, device: HKDevice?,
                metadata: [String: Any]?) {}
}
open class HKWorkout: HKSample, @unchecked Sendable {}

public enum HKAuthorizationStatus: Int, Sendable { case notDetermined, sharingDenied, sharingAuthorized }
public struct HKQueryOptions: OptionSet, Sendable {
    public var rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let strictStartDate = Self(rawValue: 1)
}
open class HKQuery: NSObject {
    public static func predicateForObjects(withMetadataKey key: String, allowedValues: [Any]) -> NSPredicate {
        NSPredicate(value: true)
    }
    public static func predicateForSamples(withStart start: Date?, end: Date?,
                                           options: HKQueryOptions = []) -> NSPredicate { NSPredicate(value: true) }
}

open class HKHealthStore: NSObject, @unchecked Sendable {
    public static func isHealthDataAvailable() -> Bool { true }
    open func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus { .notDetermined }
    open func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {}
    open func save(_ objects: [HKObject]) async throws {}
    open func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws -> Int { 0 }
}

public enum HKWorkoutActivityType: Int, Sendable {
    case running, walking, cycling, swimming, hiking, traditionalStrengthTraining, mixedCardio, swimBikeRun, other
}
public enum HKWorkoutSessionLocationType: Int, Sendable { case unknown, indoor, outdoor }
open class HKWorkoutConfiguration: NSObject {
    open var activityType = HKWorkoutActivityType.other
    open var locationType = HKWorkoutSessionLocationType.unknown
}
public enum HKWorkoutEventType: Int, Sendable { case pause, resume, lap }
open class HKWorkoutEvent: NSObject, @unchecked Sendable {
    public let dateInterval: DateInterval
    public init(type: HKWorkoutEventType, dateInterval: DateInterval, metadata: [String: Any]?) {
        self.dateInterval = dateInterval
    }
}
open class HKSeriesBuilder: NSObject {}
open class HKWorkoutRouteBuilder: HKSeriesBuilder {
    open func insertRouteData(_ locations: [CLLocation]) async throws {}
    open func finishRoute(with workout: HKWorkout, metadata: [String: Any]?) async throws {}
}
open class HKWorkoutBuilder: NSObject {
    public init(healthStore: HKHealthStore, configuration: HKWorkoutConfiguration, device: HKDevice?) {}
    open func beginCollection(at date: Date) async throws {}
    open func addSamples(_ samples: [HKSample]) async throws {}
    open func addWorkoutEvents(_ events: [HKWorkoutEvent]) async throws {}
    open func addMetadata(_ metadata: [String: Any]) async throws {}
    open func endCollection(at date: Date) async throws {}
    open func finishWorkout() async throws -> HKWorkout? { nil }
    open func seriesBuilder(for type: HKSeriesType) -> HKSeriesBuilder? { nil }
}
