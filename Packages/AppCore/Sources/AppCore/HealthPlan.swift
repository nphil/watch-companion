import Foundation
import WatchData
import WatchStore

/// What changes of the store mean for Health. It keeps in the store what was written of days, nights and workouts,
/// so that what no longer holds is deleted.
struct HealthPlan {
    /// What Health has to delete and save.
    private(set) var items: [HealthItem] = []
    /// What to keep once Health has `items`, by key; nil removes it.
    private var records: [String: Data?] = [:]

    private let store: WatchStore
    private let kinds: Set<HealthKind>
    private let positions: [HealthKind: Int]

    /// `positions` are the change numbers up to which each kind is in Health.
    init(store: WatchStore, kinds: Set<HealthKind>, positions: [HealthKind: Int]) {
        (self.store, self.kinds, self.positions) = (store, kinds, positions)
    }

    private struct Entry: Codable {
        /// Nil for sleep.
        var quantity: HealthQuantity?
        var start: Int
        var end: Int
        /// A sleep stage for sleep.
        var value: Double
        var version: Int
    }

    private struct WorkoutRecord: Codable {
        var version: Int
        var start: Int
        var end: Int
        var distance: Double?
        var energy: Double?
    }

    /// Something the store says now.
    private struct Wanted {
        var id: String
        var quantity: HealthQuantity?
        var start: Int
        var end: Int
        var value: Double
    }

    private static let slot = 900

    private static let series: [Metric: (HealthQuantity, HealthKind)] = [
        .heartRate: (.heartRate, .heartRate), .respiration: (.breathing, .breathing), .spo2: (.bloodOxygen, .bloodOxygen),
    ]

    private static let totals: [Metric: (HealthQuantity, HealthKind)] = [
        .steps: (.steps, .steps), .floors: (.floors, .steps), .distance: (.distance, .distance),
        .activeCalories: (.activeEnergy, .energy),
    ]

    /// The kinds a change of a day's record concerns.
    private static let dayKinds: [HealthKind] = [.heartRate, .steps, .distance, .energy]

    private func isNew(_ change: Change, for kind: HealthKind) -> Bool {
        kinds.contains(kind) && change.number > positions[kind, default: 0]
    }

    /// Every change but the workouts themselves, which go one by one (`workout`).
    mutating func add(_ changes: some Sequence<Change>) throws {
        var days: [Int: Int] = [:], variability: [Int: Int] = [:]
        func note(_ day: Int, _ number: Int, in days: inout [Int: Int]) { days[day] = max(days[day] ?? 0, number) }
        for change in changes {
            switch change.item {
            case .samples(let metric, let hour):
                if case let (quantity, kind)? = Self.series[metric] {
                    if isNew(change, for: kind) { try series(quantity, metric, hour: hour, change.number, kind) }
                } else if case let (_, kind)? = Self.totals[metric], isNew(change, for: kind) {
                    // Local time lies within -12 and +14 hours of UTC.
                    for day in (hour * 3600 - 43200) / 86400...(hour * 3600 + 3599 + 50400) / 86400 {
                        note(day, change.number, in: &days)
                    }
                }
            case .day(let day):
                if Self.dayKinds.contains(where: { isNew(change, for: $0) }) {
                    note(day.daysSince1970, change.number, in: &days)
                }
            case .night(let id):
                guard isNew(change, for: .sleep) || isNew(change, for: .hrv) else { continue }
                let night = try store.night(id: id)
                if isNew(change, for: .sleep) { try sleep(id, night, change.number) }
                if let night, !night.isNap, isNew(change, for: .hrv) {
                    note(night.day.daysSince1970, change.number, in: &variability)
                }
            case .activity(let id):
                // The day's totals give up what a workout carries itself.
                guard kinds.contains(.distance) || kinds.contains(.energy), let span = try span(ofWorkout: id) else { continue }
                let offset = try zone(around: span.start).offset(at: span.start)
                for time in [span.start, span.end] { note((time + offset) / 86400, change.number, in: &days) }
            }
        }
        for (day, number) in days.sorted(by: { $0.key < $1.key }) { try self.day(day, number) }
        for (day, number) in variability.sorted(by: { $0.key < $1.key }) { try hrv(day, number) }
    }

    /// Call once Health has `items`.
    func commit() throws {
        for (key, data) in records { try store.set(data.map { String(decoding: $0, as: UTF8.self) }, for: key) }
    }

    // MARK: Series

    private mutating func series(_ quantity: HealthQuantity, _ metric: Metric, hour: Int, _ number: Int,
                                 _ kind: HealthKind) throws {
        guard let chunk = try store.chunks(metric, hours: hour...hour).first else { return }
        // A sample vanished since this hour was written: the whole hour is written anew.
        if chunk.removedAt > positions[kind, default: 0] {
            items.append(.deletion(.span(quantity, from: hour * 3600, to: (hour + 1) * 3600)))
        }
        for point in chunk.points where point.value > 0 {
            items.append(.sample(HealthSample(id: "\(quantity.rawValue)-\(point.time)", version: number,
                                              quantity: quantity, start: point.time, end: point.time,
                                              value: point.value)))
        }
    }

    // MARK: Days

    private mutating func day(_ day: Int, _ number: Int) throws {
        var managed: Set<HealthQuantity> = []
        if kinds.contains(.heartRate) { managed.insert(.restingHeartRate) }
        if kinds.contains(.steps) { managed.formUnion([.steps, .floors]) }
        if kinds.contains(.distance) { managed.insert(.distance) }
        if kinds.contains(.energy) { managed.formUnion([.activeEnergy, .restingEnergy]) }
        guard !managed.isEmpty else { return }

        var wanted: [Wanted] = []
        if let record = try store.day(LocalDay(daysSince1970: day)) {
            let start = day * 86400 - record.utcOffset
            let workouts = try self.workouts(around: start)
            if managed.contains(.restingHeartRate), let rate = record.restingHeartRate, rate > 0 {
                wanted.append(Wanted(id: "restingHeartRate-\(day)", quantity: .restingHeartRate, start: start,
                                     end: min(max(record.asOf, start), start + 86399), value: Double(rate)))
            }
            let zone = try self.zone(around: start, fallback: record.utcOffset)
            for (metric, (quantity, _)) in Self.totals where managed.contains(quantity) {
                var slots = try self.slots(metric, day: day, zone: zone)
                if quantity == .distance || quantity == .activeEnergy {
                    for workout in workouts {
                        guard let amount = quantity == .distance ? workout.distance : workout.energy,
                              workout.end > workout.start else { continue }
                        let inDay = min(workout.end, start + 86400) - max(workout.start, start)
                        guard inDay > 0 else { continue }
                        deduct(amount * Double(inDay) / Double(workout.end - workout.start), from: &slots,
                               between: workout.start, and: workout.end)
                    }
                }
                wanted += slots.filter { $0.value > 0.001 }.map {
                    Wanted(id: "\(quantity.rawValue)-\(day)-\($0.start)", quantity: quantity, start: $0.start,
                           end: max($0.last, $0.start + 1), value: $0.value)
                }
            }
            if managed.contains(.restingEnergy) { wanted += try restingEnergy(day, record) }
        }
        try update("health.day.\(day)", wanted, number) { entry in entry.quantity.map { !managed.contains($0) } ?? false }
    }

    private struct Slot {
        var start: Int
        /// The time of the last reading that added to it.
        var last: Int
        var value: Double
    }

    /// The increments of a running total, in quarter hours. A reading on a quarter hour belongs to the one before.
    private func slots(_ metric: Metric, day: Int, zone: Zone) throws -> [Slot] {
        let midnight = day * 86400
        var slots: [Slot] = []
        var reached = 0.0
        for point in try store.samples(metric, from: midnight - 2 * 86400, to: midnight + 3 * 86400) {
            let offset = zone.offset(at: point.time)
            guard (point.time + offset) / 86400 == day, point.value > reached else { continue }
            let added = point.value - reached
            reached = point.value
            let start = max((point.time - 1) / Self.slot, (midnight - offset) / Self.slot) * Self.slot
            if slots.last?.start == start {
                slots[slots.count - 1].value += added
                slots[slots.count - 1].last = point.time
            } else {
                slots.append(Slot(start: start, last: point.time, value: added))
            }
        }
        return slots
    }

    /// Takes a workout's amount out of the quarter hours it lies in.
    private func deduct(_ amount: Double, from slots: inout [Slot], between start: Int, and end: Int) {
        var left = amount
        for index in slots.indices where slots[index].start < end + Self.slot && slots[index].start + Self.slot > start {
            guard left > 0 else { return }
            let taken = min(slots[index].value, left)
            slots[index].value -= taken
            left -= taken
        }
    }

    /// Resting energy burns evenly over the part of the day that passed.
    private func restingEnergy(_ day: Int, _ record: DayRecord) throws -> [Wanted] {
        guard let total = record.totalCalories else { return [] }
        let resting = Double(total - (record.activeCalories ?? 0))
        let midnight = day * 86400 - record.utcOffset
        let to = midnight + min(max(record.asOf - midnight + 1, 0), 86400)
        // After a change of time zone the day before may reach into this one.
        let before = try store.day(LocalDay(daysSince1970: day - 1))
        let from = max(midnight, before.map { day * 86400 - $0.utcOffset } ?? midnight)
        guard resting > 0, to > from else { return [] }
        return stride(from: from / Self.slot * Self.slot, to: to, by: Self.slot).map { slot in
            let start = max(slot, from), end = min(slot + Self.slot, to)
            return Wanted(id: "restingEnergy-\(day)-\(slot)", quantity: .restingEnergy, start: start, end: end,
                          value: resting * Double(end - start) / Double(to - from))
        }
    }

    private struct Zone {
        /// The watch's offset in minutes, at times with day totals.
        let points: [Point]
        let fallback: Int

        func offset(at time: Int) -> Int {
            var low = 0, high = points.count
            while low < high {
                let middle = (low + high) / 2
                if points[middle].time <= time { low = middle + 1 } else { high = middle }
            }
            if low > 0 { return Int(points[low - 1].value) * 60 }
            return points.first.map { Int($0.value) * 60 } ?? fallback
        }
    }

    private func zone(around time: Int, fallback: Int = 0) throws -> Zone {
        let points = try store.samples(.utcOffset, from: time - 2 * 86400, to: time + 3 * 86400)
        return Zone(points: points, fallback: fallback)
    }

    // MARK: Nights

    private mutating func sleep(_ id: String, _ night: Night?, _ number: Int) throws {
        var wanted: [Wanted] = []
        if let night {
            let stages: [(Int, Int, HealthStage)] = night.stages.isEmpty
                ? [(night.start, night.end, .asleep)]
                : night.stages.compactMap { stage in
                    let value: HealthStage? = switch stage.sleepLevel {
                    case .awake: .awake
                    case .light: .light
                    case .deep: .deep
                    case .rem: .rem
                    case .unmeasurable: nil
                    }
                    return value.map { (stage.start, stage.end, $0) }
                }
            wanted = stages.filter { $0.1 > $0.0 }.map { start, end, stage in
                Wanted(id: "sleep-\(id)-\(start)", quantity: nil, start: start, end: end, value: Double(stage.rawValue))
            }
        }
        try update("health.night.\(id)", wanted, number)
    }

    /// The HRV of the night, over the day's longest sleep.
    private mutating func hrv(_ day: Int, _ number: Int) throws {
        let night = try store.nights(on: LocalDay(daysSince1970: day))
            .filter { !$0.isNap && $0.hrv != nil }.max { $0.end - $0.start < $1.end - $1.start }
        let wanted = night.flatMap { night in
            night.hrv.map {
                Wanted(id: "hrv-\(day)", quantity: .hrv, start: night.start, end: night.end, value: Double($0))
            }
        }
        try update("health.hrv.\(day)", wanted.map { [$0] } ?? [], number)
    }

    // MARK: What was written

    /// Saves what is new or different and deletes what is no longer there. `keep` spares entries this run does not
    /// decide about.
    private mutating func update(_ key: String, _ wanted: [Wanted], _ number: Int,
                                 keep: (Entry) -> Bool = { _ in false }) throws {
        let old = try value([String: Entry].self, key) ?? [:]
        var new = old.filter { keep($0.value) }
        var saved: [HealthItem] = []
        for item in wanted {
            // Resting energy is recomputed from rounded totals: less than half a kilocalorie is no change.
            let tolerance = item.quantity == .restingEnergy ? 0.5 : 0.001
            if let entry = old[item.id], abs(entry.value - item.value) <= tolerance,
               item.quantity == .restingHeartRate || (entry.start, entry.end) == (item.start, item.end) {
                new[item.id] = entry
                continue
            }
            let version = max(number, (old[item.id]?.version ?? 0) + 1)
            new[item.id] = Entry(quantity: item.quantity, start: item.start, end: item.end, value: item.value,
                                 version: version)
            if let quantity = item.quantity {
                saved.append(.sample(HealthSample(id: item.id, version: version, quantity: quantity, start: item.start,
                                                  end: item.end, value: item.value)))
            } else if let stage = HealthStage(rawValue: Int(item.value)) {
                saved.append(.sleep(HealthSleep(id: item.id, version: version, stage: stage, start: item.start,
                                                end: item.end)))
            }
        }
        let gone = old.filter { new[$0.key] == nil }
        for (quantity, entries) in Dictionary(grouping: gone, by: \.value.quantity) {
            let ids = entries.map(\.key).sorted()
            items.append(.deletion(quantity.map { .samples(ids, $0) } ?? .sleep(ids)))
        }
        items += saved
        if !saved.isEmpty || !gone.isEmpty {
            let kept: Data? = if new.isEmpty { nil } else { try JSONEncoder().encode(new) }
            records[key] = kept
        }
    }

    private func value<Value: Decodable>(_ type: Value.Type, _ key: String) throws -> Value? {
        try store.value(for: key).flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }

    // MARK: Workouts

    private static func key(workout id: String) -> String { "health.workout.\(id)" }

    private func workouts(around midnight: Int) throws -> [WorkoutRecord] {
        try store.activities(before: midnight + 129_600, limit: 50).filter { $0.start >= midnight - 86400 }
            .compactMap { try value(WorkoutRecord.self, Self.key(workout: $0.id)) }
    }

    /// When an activity was; of one that was removed, when the workout written of it was.
    private func span(ofWorkout id: String) throws -> (start: Int, end: Int)? {
        if let activity = try store.activity(id: id) { return (activity.start, activity.start + activity.duration) }
        return try value(WorkoutRecord.self, Self.key(workout: id)).map { ($0.start, $0.end) }
    }

    /// What Health has to save or delete for a change of an activity; nil when it is up to date. `commit` keeps that it is.
    mutating func workout(_ id: String, _ number: Int) throws -> HealthItem? {
        let written = try value(WorkoutRecord.self, Self.key(workout: id))
        if let written, written.version >= number { return nil }
        guard let summary = try store.activity(id: id) else {
            guard let written else { return nil }
            // Its record stays: `add` learns from it which days get back what the workout carried.
            records[Self.key(workout: id)] = try JSONEncoder().encode(
                WorkoutRecord(version: number, start: written.start, end: written.end))
            return .deletion(.workout(id))
        }
        // Without the watch's file there is still the summary.
        let recording = try? store.recording(ofActivity: id)
        let start = summary.start
        var end = start + max(summary.duration, 1)
        var route: [TrackPoint] = [], heartRate: [Point] = []
        if let recording {
            end = max(end, start + Int(recording.sessions.compactMap(\.elapsedTime).reduce(0, +).rounded()))
            let track = recording.track
            for i in 0..<track.count {
                let point = track[i]
                let time = Int(point.time.timeIntervalSince1970)
                guard time >= start else { continue }
                end = max(end, time)
                if point.latitude != nil, point.longitude != nil { route.append(point) }
                if let rate = point.heartRate, rate > 0 { heartRate.append(Point(time: time, value: Double(rate))) }
            }
        }
        let span = DateInterval(start: Date(timeIntervalSince1970: Double(start)), duration: Double(end - start))
        let pauses = recording?.pauses.compactMap { $0.intersection(with: span) } ?? []
        let laps = recording?.laps.compactMap { lap -> DateInterval? in
            guard let begin = lap.start, let length = lap.elapsedTime ?? lap.timerTime, length > 0 else { return nil }
            return DateInterval(start: begin, duration: length).intersection(with: span)
        } ?? []
        let resting = try restingPerSecond(at: start) ?? 0
        let energy = summary.calories.map { max(0, Double($0) - resting * Double(end - start)) }
        records[Self.key(workout: id)] = try JSONEncoder().encode(
            WorkoutRecord(version: number, start: start, end: end, distance: summary.distance, energy: energy))
        return .workout(HealthWorkout(id: id, version: number, sport: summary.sport, name: summary.name, start: start,
                                      end: end, distance: summary.distance, activeEnergy: energy, heartRate: heartRate,
                                      route: route, pauses: pauses, laps: laps))
    }

    private func restingPerSecond(at time: Int) throws -> Double? {
        let offset = try zone(around: time).offset(at: time)
        guard let day = try store.day(LocalDay(daysSince1970: (time + offset) / 86400)),
              let total = day.totalCalories else { return nil }
        let midnight = day.day.daysSince1970 * 86400 - day.utcOffset
        let passed = min(max(day.asOf - midnight + 1, 0), 86400)
        return passed > 0 ? Double(total - (day.activeCalories ?? 0)) / Double(passed) : nil
    }
}
