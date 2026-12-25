import AppCore
import CoreLocation
import Foundation
import HealthKit
import WatchData

/// Writes to Apple Health. Every object carries a sync identifier and version, so that writing it again replaces
/// it instead of adding a second one.
struct HealthKitWriter: HealthWriting {
    private let health = HKHealthStore()

    enum Problem: Error {
        /// The phone was locked: the workout is in Health, its route not yet.
        case routeWaits
    }

    private static let perMinute = HKUnit.count().unitDivided(by: .minute())

    private static func type(_ quantity: HealthQuantity) -> (type: HKQuantityType, unit: HKUnit) {
        switch quantity {
        case .heartRate: (HKQuantityType(.heartRate), perMinute)
        case .restingHeartRate: (HKQuantityType(.restingHeartRate), perMinute)
        case .hrv: (HKQuantityType(.heartRateVariabilityRMSSD), .secondUnit(with: .milli))
        case .breathing: (HKQuantityType(.respiratoryRate), perMinute)
        case .bloodOxygen: (HKQuantityType(.oxygenSaturation), .percent())
        case .steps: (HKQuantityType(.stepCount), .count())
        case .floors: (HKQuantityType(.flightsClimbed), .count())
        case .distance: (HKQuantityType(.distanceWalkingRunning), .meter())
        case .activeEnergy: (HKQuantityType(.activeEnergyBurned), .kilocalorie())
        case .restingEnergy: (HKQuantityType(.basalEnergyBurned), .kilocalorie())
        }
    }

    private static let sleepType = HKCategoryType(.sleepAnalysis)
    private static let distances = [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
                                    HKQuantityType(.distanceSwimming)]
    /// What an object of a workout can be.
    private static var workoutTypes: [HKSampleType] {
        [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate),
         HKQuantityType(.activeEnergyBurned)] + distances
    }

    /// What a kind writes; the first type decides whether it is allowed at all.
    private static func types(_ kind: HealthKind) -> [HKSampleType] {
        switch kind {
        case .heartRate: [type(.heartRate).type, type(.restingHeartRate).type]
        case .hrv: [type(.hrv).type]
        case .sleep: [sleepType]
        case .steps: [type(.steps).type, type(.floors).type]
        case .distance: [type(.distance).type]
        case .energy: [type(.activeEnergy).type, type(.restingEnergy).type]
        case .workouts: workoutTypes
        case .bloodOxygen: [type(.bloodOxygen).type]
        case .breathing: [type(.breathing).type]
        }
    }

    private func isAllowed(_ type: HKObjectType) -> Bool {
        health.authorizationStatus(for: type) == .sharingAuthorized
    }

    func permission(for kind: HealthKind) async -> HealthPermission {
        switch health.authorizationStatus(for: Self.types(kind)[0]) {
        case .sharingAuthorized: .allowed
        case .sharingDenied: .refused
        default: .unasked
        }
    }

    func ask() async {
        // A refusal is no error: it shows in `permission`.
        try? await health.requestAuthorization(toShare: Set(HealthKind.allCases.flatMap(Self.types)), read: [])
    }

    func write(_ items: [HealthItem], from watch: HealthDevice) async throws {
        let device = HKDevice(name: watch.name, manufacturer: nil, model: nil, hardwareVersion: nil,
                              firmwareVersion: nil, softwareVersion: watch.software, localIdentifier: nil,
                              udiDeviceIdentifier: nil)
        var samples: [HKObject] = []
        var workouts: [HealthWorkout] = []
        // All deletions happen here, before anything is saved.
        for item in items {
            switch item {
            case .deletion(let deletion): try await delete(deletion)
            case .sample(let sample):
                let (type, unit) = Self.type(sample.quantity)
                guard isAllowed(type) else { continue }
                // Health counts a percentage as a fraction.
                let value = sample.quantity == .bloodOxygen ? sample.value / 100 : sample.value
                samples.append(Self.sample(type, HKQuantity(unit: unit, doubleValue: value), sample.start, sample.end,
                                           device, Self.metadata(sample.id, sample.version)))
            case .sleep(let stage):
                guard isAllowed(Self.sleepType) else { continue }
                let value: HKCategoryValueSleepAnalysis = switch stage.stage {
                case .asleep: .asleepUnspecified
                case .awake: .awake
                case .light: .asleepCore
                case .deep: .asleepDeep
                case .rem: .asleepREM
                }
                samples.append(HKCategorySample(type: Self.sleepType, value: value.rawValue,
                                                start: Self.date(stage.start), end: Self.date(stage.end),
                                                device: device, metadata: Self.metadata(stage.id, stage.version)))
            case .workout(let workout): workouts.append(workout)
            }
        }
        if !samples.isEmpty { try await health.save(samples) }
        for workout in workouts { try await save(workout, device) }
    }

    private func delete(_ deletion: HealthDeletion) async throws {
        let type: HKSampleType
        let predicate: NSPredicate
        switch deletion {
        case .workout(let id):
            return try await deleteWorkout(id)
        case .samples(let ids, let quantity):
            type = Self.type(quantity).type
            predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: ids)
        case .sleep(let ids):
            type = Self.sleepType
            predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: ids)
        case .span(let quantity, let from, let to):
            type = Self.type(quantity).type
            // Times are whole seconds: half a second less keeps `to` itself out.
            predicate = HKQuery.predicateForSamples(withStart: Self.date(from),
                                                    end: Self.date(to).addingTimeInterval(-0.5),
                                                    options: .strictStartDate)
        }
        // Without the permission nothing of ours can be there to delete.
        guard isAllowed(type) else { return }
        _ = try await health.deleteObjects(of: type, predicate: predicate)
    }

    private static func date(_ time: Int) -> Date { Date(timeIntervalSince1970: Double(time)) }

    private static func metadata(_ id: String, _ version: Int) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: version]
    }

    private static func sample(_ type: HKQuantityType, _ quantity: HKQuantity, _ start: Int, _ end: Int,
                               _ device: HKDevice, _ metadata: [String: Any]) -> HKQuantitySample {
        let begin = date(start)
        var finish = date(end)
        if type.isMaximumDurationRestricted {
            finish = min(finish, begin.addingTimeInterval(type.maximumAllowedDuration))
        }
        if type.isMinimumDurationRestricted {
            finish = max(finish, begin.addingTimeInterval(type.minimumAllowedDuration))
        }
        return HKQuantitySample(type: type, quantity: quantity, start: begin, end: finish, device: device,
                                metadata: metadata)
    }

    // MARK: Workouts

    private static func activity(_ sport: String) -> HKWorkoutActivityType {
        switch sport {
        case "running": .running
        case "walking": .walking
        case "cycling": .cycling
        case "swimming": .swimming
        case "hiking", "mountaineering": .hiking
        case "training": .traditionalStrengthTraining
        case "fitness_equipment": .mixedCardio
        case "multisport": .swimBikeRun
        default: .other
        }
    }

    /// The workout and everything that was written with it.
    private func deleteWorkout(_ id: String) async throws {
        let own = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id])
        for type in Self.workoutTypes where isAllowed(type) {
            _ = try await health.deleteObjects(of: type, predicate: own)
        }
    }

    private func save(_ workout: HealthWorkout, _ device: HKDevice) async throws {
        // An older version of it, or what an earlier try left behind, goes first.
        try await deleteWorkout(workout.id)

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activity(workout.sport)
        configuration.locationType = workout.route.isEmpty ? .unknown : .outdoor
        let builder = HKWorkoutBuilder(healthStore: health, configuration: configuration, device: device)
        try await builder.beginCollection(at: Self.date(workout.start))

        func metadata(_ part: String?) -> [String: Any] {
            var values = Self.metadata(part.map { "\(workout.id)-\($0)" } ?? workout.id, workout.version)
            values[HKMetadataKeyExternalUUID] = workout.id
            return values
        }
        var samples: [HKSample] = []
        let heartRate = Self.type(.heartRate)
        if isAllowed(heartRate.type) {
            samples += workout.heartRate.map {
                Self.sample(heartRate.type, HKQuantity(unit: heartRate.unit, doubleValue: $0.value), $0.time, $0.time,
                            device, metadata("hr-\($0.time)"))
            }
        }
        let distanceType = switch workout.sport {
        case "cycling": HKQuantityType(.distanceCycling)
        case "swimming": HKQuantityType(.distanceSwimming)
        default: HKQuantityType(.distanceWalkingRunning)
        }
        if let distance = workout.distance, distance > 0, isAllowed(distanceType) {
            samples.append(Self.sample(distanceType, HKQuantity(unit: .meter(), doubleValue: distance), workout.start,
                                       workout.end, device, metadata("distance")))
        }
        let energyType = Self.type(.activeEnergy)
        if let energy = workout.activeEnergy, energy > 0, isAllowed(energyType.type) {
            samples.append(Self.sample(energyType.type, HKQuantity(unit: energyType.unit, doubleValue: energy),
                                       workout.start, workout.end, device, metadata("energy")))
        }
        if !samples.isEmpty { try await builder.addSamples(samples) }

        var events: [HKWorkoutEvent] = []
        for pause in workout.pauses {
            events.append(HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pause.start, duration: 0),
                                         metadata: nil))
            events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pause.end, duration: 0),
                                         metadata: nil))
        }
        events += workout.laps.map { HKWorkoutEvent(type: .lap, dateInterval: $0, metadata: nil) }
        if !events.isEmpty {
            try await builder.addWorkoutEvents(events.sorted { $0.dateInterval.start < $1.dateInterval.start })
        }

        let route = workout.route.isEmpty || !isAllowed(HKSeriesType.workoutRoute()) ? nil
            : builder.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder
        if let route {
            try await route.insertRouteData(workout.route.compactMap(Self.location))
        }
        var about = metadata(nil)
        about[HKMetadataKeyWorkoutBrandName] = workout.name
        try await builder.addMetadata(about)
        try await builder.endCollection(at: Self.date(workout.end))
        let saved = try await builder.finishWorkout()
        if let route {
            guard let saved else { throw Problem.routeWaits }
            try await route.finishRoute(with: saved, metadata: metadata("route"))
        }
    }

    private static func location(_ point: TrackPoint) -> CLLocation? {
        guard let latitude = point.latitude, let longitude = point.longitude else { return nil }
        // The watch does not say how exact a fix is; these are what its GPS typically reaches, in metres.
        return CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                          altitude: point.altitude ?? 0, horizontalAccuracy: 5,
                          verticalAccuracy: point.altitude == nil ? -1 : 10, course: -1, speed: point.speed ?? -1,
                          timestamp: point.time)
    }
}
