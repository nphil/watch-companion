import Foundation
import Synchronization
import Testing
import WatchData
import WatchStore
@testable import AppCore

private final class Memory: Vault {
    private let values = Mutex<[String: Data]>([:])
    func data(for key: String) -> Data? { values.withLock { $0[key] } }
    func set(_ data: Data?, for key: String) { values.withLock { $0[key] = data } }
}

/// What each made-up piece says, by its bytes.
private final class Pieces: Sendable {
    private let reports = Mutex<[String: WatchReport]>([:])
    subscript(name: String) -> WatchReport? {
        get { reports.withLock { $0[name] } }
        set { reports.withLock { $0[name] = newValue } }
    }
}

private struct ScriptReader: WatchReader {
    var version: Int
    var pieces: Pieces
    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        pieces[String(decoding: bytes, as: UTF8.self)]
    }
    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }
}

private struct Refusal: Error {}

/// Health as HealthKit behaves: an ID is replaced only by a larger version.
private actor FakeHealth: HealthWriting {
    private(set) var samples: [String: HealthSample] = [:]
    private(set) var sleep: [String: HealthSleep] = [:]
    private(set) var workouts: [String: HealthWorkout] = [:]
    private(set) var writes: [[HealthItem]] = []
    private(set) var sheets = 0
    private var permissions: [HealthKind: HealthPermission] = [:]
    private var writesLeft = Int.max
    private var takesWorkouts = true

    func set(_ kind: HealthKind, _ permission: HealthPermission) { permissions[kind] = permission }
    func fail(after writes: Int) { writesLeft = writes }
    func lock(workouts: Bool) { takesWorkouts = !workouts }

    func permission(for kind: HealthKind) -> HealthPermission { permissions[kind] ?? .allowed }
    /// iOS's sheet: the person allows everything that was not asked about.
    func ask() {
        sheets += 1
        for (kind, permission) in permissions where permission == .unasked { permissions[kind] = .allowed }
    }

    func write(_ items: [HealthItem], from device: HealthDevice) throws {
        guard writesLeft > 0 else { throw Refusal() }
        writesLeft -= 1
        writes.append(items)
        for item in items {
            switch item {
            case .sample(let sample):
                if sample.version > samples[sample.id]?.version ?? 0 { samples[sample.id] = sample }
            case .sleep(let stage):
                if stage.version > sleep[stage.id]?.version ?? 0 { sleep[stage.id] = stage }
            case .workout(let workout):
                guard takesWorkouts else { throw Refusal() }
                workouts[workout.id] = workout
            case .deletion(.samples(let ids, _)): for id in ids { samples[id] = nil }
            case .deletion(.sleep(let ids)): for id in ids { sleep[id] = nil }
            case .deletion(.workout(let id)):
                guard takesWorkouts else { throw Refusal() }
                workouts[id] = nil
            case .deletion(.span(let quantity, let from, let to)):
                samples = samples.filter { !($0.value.quantity == quantity && (from..<to).contains($0.value.start)) }
            }
        }
    }

    func total(_ quantity: HealthQuantity) -> Double {
        samples.values.filter { $0.quantity == quantity }.reduce(0) { $0 + $1.value }
    }

    func values(_ quantity: HealthQuantity) -> [HealthSample] {
        samples.values.filter { $0.quantity == quantity }.sorted { $0.start < $1.start }
    }
}

private let day = 20_000
private let midnight = day * 86_400
private func date(_ time: Int) -> Date { Date(timeIntervalSince1970: Double(time)) }

/// A piece with running totals: (UTC seconds, local day, steps, metres).
private func totals(offset: Int = 0, _ readings: [(Int, Int, Int, Double)], heart: [(Int, Int)] = [],
                    restingPerDay: Int? = nil) -> WatchReport {
    var monitoring = Monitoring()
    monitoring.utcOffset = offset
    monitoring.totals = readings.map { time, day, steps, metres in
        ActivityTotal(time: date(time), day: LocalDay(daysSince1970: day), activity: .walking, steps: steps,
                      distance: metres)
    }
    monitoring.heartRate = heart.map { Sample(time: date($0.0), value: $0.1) }
    monitoring.restingEnergyPerDay = restingPerDay
    return WatchReport(utcOffset: offset, monitoring: monitoring)
}

private func night(_ stages: [(Int, Int, SleepLevel)]) -> WatchReport {
    var sleep = Sleep()
    sleep.start = date(stages.first!.0)
    sleep.end = date(stages.last!.1)
    sleep.stages = stages.map { SleepStage(start: date($0.0), end: date($0.1), level: $0.2) }
    return WatchReport(sleep: sleep)
}

private func run(at start: Int, seconds: Int, metres: Double, calories: Int) -> WatchReport {
    var session = ActivitySession()
    session.sport = .running
    session.start = date(start)
    session.elapsedTime = Double(seconds)
    session.timerTime = Double(seconds)
    session.distance = metres
    session.calories = calories
    var activity = Activity()
    activity.sessions = [session]
    for second in stride(from: 0, through: seconds, by: 60) {
        activity.track.append(TrackPoint(time: date(start + second), latitude: 1, longitude: 2, heartRate: 140))
    }
    activity.pauses = [DateInterval(start: date(start + 60), duration: 30)]
    return WatchReport(activity: activity)
}

private final class Fixture: Sendable {
    let folder = FileManager.default.temporaryDirectory.appending(path: "health-\(UUID().uuidString)")
    let pieces = Pieces(), settings = Memory(), health = FakeHealth()

    deinit { try? FileManager.default.removeItem(at: folder) }

    var service: HealthService { HealthService(settings: settings, writer: health) }

    func store(version: Int = 1) throws -> WatchStore {
        try WatchStore(folder: folder, reader: ScriptReader(version: version, pieces: pieces))
    }

    func add(_ name: String, _ report: WatchReport, to store: WatchStore) throws {
        pieces[name] = report
        try store.importFile(Array(name.utf8), defaultUTCOffset: 0)
    }

    func on(_ kinds: HealthKind...) async -> HealthService {
        let service = service
        for kind in kinds { await service.set(kind, isOn: true) }
        return service
    }
}

@Test func totalsBecomeQuarterHoursWithStableIDs() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("a", totals([(midnight + 600, day, 100, 80), (midnight + 1200, day, 250, 190),
                                 (midnight + 1500, day, 250, 190)]), to: store)
    let service = await fixture.on(.steps, .distance)
    try await service.send(from: store)

    let steps = await fixture.health.values(.steps)
    #expect(steps.map(\.id) == ["steps-20000-\(midnight)", "steps-20000-\(midnight + 900)"])
    #expect(steps.map(\.value) == [100, 150])
    #expect(steps.map(\.start) == [midnight, midnight + 900])
    #expect(steps.map(\.end) == [midnight + 600, midnight + 1200])
    #expect(await fixture.health.total(.distance) == 190)

    let writes = await fixture.health.writes.count
    try await service.send(from: store)
    #expect(await fixture.health.writes.count == writes)

    // A later reading adds to the day: what was written stays as it is.
    try fixture.add("b", totals([(midnight + 1700, day, 300, 230)]), to: store)
    try await service.send(from: store)
    let added = await fixture.health.writes.last!
    #expect(added.count == 2)
    #expect(await fixture.health.total(.steps) == 300)

    // Even a phone that forgot how far it got writes the same IDs, and nothing doubles.
    try store.set(nil, for: "health.at")
    try store.set(nil, for: "health.day.20000")
    let before = await fixture.health.samples.mapValues(\.value)
    try await service.send(from: store)
    #expect(await fixture.health.samples.mapValues(\.value) == before)
}

@Test func aReadingAtMidnightClosesTheDayAndTheNextStartsAnew() async throws {
    let fixture = Fixture(), store = try fixture.store()
    let next = midnight + 86_400
    try fixture.add("a", totals([(next - 1000, day, 40, 30), (next, day, 90, 70), (next + 60, day + 1, 10, 8)]),
                    to: store)
    let service = await fixture.on(.steps)
    try await service.send(from: store)

    let steps = await fixture.health.values(.steps)
    #expect(steps.map(\.start) == [next - 1800, next - 900, next])
    #expect(steps.map(\.value) == [40, 50, 10])
    #expect(steps.map { $0.id.split(separator: "-")[1] } == ["20000", "20000", "20001"])
}

@Test func aChangeOfTimeZoneCountsEveryStepOnce() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("home", totals(offset: 0, [(midnight + 36_000, day, 1000, 700)]), to: store)
    try fixture.add("away", totals(offset: 7200, [(midnight + 50_000, day, 1600, 1100),
                                                  (midnight + 80_000, day + 1, 200, 150)]), to: store)
    let service = await fixture.on(.steps)
    try await service.send(from: store)

    #expect(await fixture.health.total(.steps) == 1800)
    // The next day starts at the new midnight, two hours earlier.
    #expect(await fixture.health.values(.steps).last?.start == (midnight + 80_000) / 900 * 900)
}

@Test func aReplacedOrVanishedSampleLeavesNoTrace() async throws {
    let fixture = Fixture(), first = try fixture.store()
    try fixture.add("a", totals([(midnight + 600, day, 500, 400), (midnight + 4000, day, 900, 700)],
                                heart: [(midnight + 10, 60), (midnight + 70, 61)]), to: first)
    let service = await fixture.on(.heartRate, .steps)
    try await service.send(from: first)
    #expect(await fixture.health.total(.steps) == 900)

    // A better reader: one heart rate reads differently, one is gone, and the steps were counted too high.
    fixture.pieces["a"] = totals([(midnight + 600, day, 450, 400)], heart: [(midnight + 70, 64)])
    let second = try fixture.store(version: 2)
    try await second.readAgain()
    try await service.send(from: second)

    #expect(await fixture.health.values(.heartRate).map(\.id) == ["heartRate-\(midnight + 70)"])
    #expect(await fixture.health.values(.heartRate).map(\.value) == [64])
    #expect(await fixture.health.total(.steps) == 450)
    #expect(await fixture.health.values(.steps).count == 1)
}

@Test func aKindSwitchedOnLaterGetsEverything() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("a", totals([(midnight + 600, day, 100, 80)], heart: [(midnight + 10, 60)]), to: store)
    let service = await fixture.on(.heartRate)
    try await service.send(from: store)
    #expect(await fixture.health.total(.steps) == 0)

    await service.set(.steps, isOn: true)
    try await service.send(from: store)
    #expect(await fixture.health.total(.steps) == 100)
    #expect(await fixture.health.writes.last!.count == 1)

    // Switched off, it stops; what is in Health stays.
    await service.set(.steps, isOn: false)
    try fixture.add("b", totals([(midnight + 1200, day, 300, 200)], heart: [(midnight + 70, 62)]), to: store)
    try await service.send(from: store)
    #expect(await fixture.health.total(.steps) == 100)
    #expect(await fixture.health.values(.heartRate).count == 2)

    await service.set(.steps, isOn: true)
    try await service.send(from: store)
    #expect(await fixture.health.total(.steps) == 300)
}

@Test func oneSheetAsksForEveryKind() async throws {
    let fixture = Fixture()
    for kind in HealthKind.allCases { await fixture.health.set(kind, .unasked) }
    let service = await fixture.on(.sleep)
    #expect(await service.snapshot.on == [.sleep])
    for kind in HealthKind.allCases { await service.set(kind, isOn: true) }
    #expect(await fixture.health.sheets == 1)
}

@Test func aRefusedKindWaitsUntilItIsAllowed() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("a", totals([(midnight + 600, day, 100, 80)]), to: store)
    await fixture.health.set(.steps, .refused)
    let service = await fixture.on(.steps)
    try await service.send(from: store)
    #expect(await fixture.health.writes.isEmpty)
    #expect(await service.snapshot.refused == [.steps])

    await fixture.health.set(.steps, .allowed)
    try await service.send(from: store)
    #expect(await fixture.health.total(.steps) == 100)
    #expect(await service.snapshot.lastWritten != nil)
}

@Test func aRunCutOffGoesOnNextTime() async throws {
    let fixture = Fixture(), store = try fixture.store()
    for index in 0..<6 {
        let start = midnight + index * 86_400
        try fixture.add("day \(index)", totals([(start + 600, day + index, 100 + index, 80)]), to: store)
    }
    let service = await fixture.on(.steps)
    await fixture.health.fail(after: 1)
    await #expect(throws: Refusal.self) { try await service.send(from: store) }
    let first = await fixture.health.values(.steps).count
    #expect(first > 0 && first < 6)

    await fixture.health.fail(after: .max)
    // A new service, as after the app was ended.
    try await fixture.service.send(from: store)
    #expect(await fixture.health.total(.steps) == 615)
    let ids = await fixture.health.writes.joined().compactMap { if case .sample(let s) = $0 { s.id } else { nil } }
    #expect(ids.count == Set(ids).count)
}

@Test func aWorkoutCarriesItsOwnDistanceAndEnergy() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("a", totals([(midnight + 3600, day, 100, 100), (midnight + 5400, day, 3600, 3300),
                                 (midnight + 86_399, day, 3700, 3400)], restingPerDay: 1920), to: store)
    let service = await fixture.on(.distance, .energy, .workouts)
    await fixture.health.lock(workouts: true)
    try fixture.add("run", run(at: midnight + 3600, seconds: 1800, metres: 3000, calories: 340), to: store)
    await #expect(throws: Refusal.self) { try await service.send(from: store) }
    // The rest did not wait for the workout.
    #expect(await fixture.health.total(.distance) == 3400)
    #expect(await fixture.health.workouts.isEmpty)

    await fixture.health.lock(workouts: false)
    try await service.send(from: store)
    let workout = try #require(await fixture.health.workouts.values.first)
    #expect(workout.id == "act-\(midnight + 3600)")
    #expect(workout.distance == 3000)
    // 1800 seconds at 1920 kilocalories a day are 40 of them.
    #expect(abs(try #require(workout.activeEnergy) - 300) < 1)
    #expect(workout.route.count == 31 && workout.heartRate.count == 31)
    #expect(workout.pauses == [DateInterval(start: date(midnight + 3660), duration: 30)])
    #expect(await fixture.health.total(.distance) == 400)
    #expect(abs(await fixture.health.total(.restingEnergy) - 1920) < 2)

    let writes = await fixture.health.writes.count
    try store.set(nil, for: "health.at")
    try await service.send(from: store)
    #expect(await fixture.health.writes.count == writes)
}

@Test func aRemovedActivityLeavesHealthAndANewNameArrives() async throws {
    let fixture = Fixture(), store = try fixture.store()
    try fixture.add("a", totals([(midnight + 3600, day, 100, 100), (midnight + 5400, day, 3600, 3300)]), to: store)
    try fixture.add("run", run(at: midnight + 3600, seconds: 1800, metres: 3000, calories: 340), to: store)
    let service = await fixture.on(.distance, .workouts), id = "act-\(midnight + 3600)"
    try await service.send(from: store)
    #expect(await fixture.health.total(.distance) == 300)

    try store.rename(activity: id, to: "Lake loop")
    try await service.send(from: store)
    #expect(await fixture.health.workouts[id]?.name == "Lake loop")

    // A locked phone does not take it now, but later.
    try store.remove(activity: id)
    await fixture.health.lock(workouts: true)
    await #expect(throws: Refusal.self) { try await service.send(from: store) }
    #expect(await fixture.health.workouts.count == 1)
    await fixture.health.lock(workouts: false)
    try await service.send(from: store)
    #expect(await fixture.health.workouts.isEmpty)
    #expect(await fixture.health.total(.distance) == 3300, "the day has its metres back")

    let writes = await fixture.health.writes.count
    try store.set(nil, for: "health.at")
    try await service.send(from: store)
    #expect(await fixture.health.writes.count == writes)
}

@Test func sleepSeenAgainReplacesItsStages() async throws {
    let fixture = Fixture(), first = try fixture.store()
    let start = midnight - 7200
    try fixture.add("a", night([(start, start + 600, .light), (start + 600, start + 1200, .deep),
                                (start + 1200, start + 1800, .rem)]), to: first)
    let service = await fixture.on(.sleep)
    try await service.send(from: first)
    #expect(await fixture.health.sleep.count == 3)

    fixture.pieces["a"] = night([(start, start + 1200, .light), (start + 1200, start + 1800, .awake)])
    let second = try fixture.store(version: 2)
    try await second.readAgain()
    try await service.send(from: second)
    let stages = await fixture.health.sleep.values.sorted { $0.start < $1.start }
    #expect(stages.map(\.stage) == [.light, .awake])
    #expect(stages.map(\.end) == [start + 1200, start + 1800])
}
