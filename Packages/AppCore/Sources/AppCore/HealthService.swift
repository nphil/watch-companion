import Foundation
import WatchStore

/// Decides what goes to Health and remembers the switches. Each kind has its own position in the store's changes,
/// so that a kind switched on later, or allowed later, gets everything, and nothing is written twice.
///
/// One instance per app.
public actor HealthService {
    public struct Snapshot: Equatable, Sendable {
        public var on: Set<HealthKind>
        /// Switched on, but iOS does not let the app write them.
        public var refused: Set<HealthKind>
        public var lastWritten: Date?
    }

    private struct Memory: Codable {
        var on: Set<HealthKind> = []
        var lastWritten: Date?
    }

    private static let memoryKey = "health.memory"
    private static let positionsKey = "health.at"
    private static let changesPerFetch = 500

    private let settings: any Vault
    private let writer: any HealthWriting
    private let now: @Sendable () -> Date
    private var memory: Memory
    private var refused: Set<HealthKind> = []
    /// The last run asked for; each one waits for the one before.
    private var running: Task<Void, any Error>?

    public init(settings: any Vault, writer: any HealthWriting, now: @escaping @Sendable () -> Date = { Date() }) {
        (self.settings, self.writer, self.now) = (settings, writer, now)
        memory = settings.data(for: Self.memoryKey).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
            ?? Memory()
    }

    public var snapshot: Snapshot {
        Snapshot(on: memory.on, refused: refused.intersection(memory.on), lastWritten: memory.lastWritten)
    }

    /// Switching a kind on asks iOS about it, once. Switching it off leaves what is in Health.
    public func set(_ kind: HealthKind, isOn: Bool) async {
        if isOn { memory.on.insert(kind) } else { memory.on.remove(kind) }
        save()
        if isOn, await writer.permission(for: kind) == .unasked { await writer.ask(for: [kind]) }
        await checkPermissions()
    }

    /// For kinds that are on although iOS was never asked, as after a restore from a backup. In the front only.
    public func askAboutUnasked() async {
        var unasked: Set<HealthKind> = []
        for kind in memory.on where await writer.permission(for: kind) == .unasked { unasked.insert(kind) }
        if !unasked.isEmpty { await writer.ask(for: unasked) }
    }

    public func checkPermissions() async {
        var refused: Set<HealthKind> = []
        for kind in memory.on where await writer.permission(for: kind) == .refused { refused.insert(kind) }
        self.refused = refused
    }

    /// Writes what Health lacks, a few hundred things at a time. Cancel the task when time runs out: what is not
    /// written goes next time. Throws what kept it from finishing.
    public func send(from store: WatchStore) async throws {
        let before = running
        let task = Task {
            _ = await before?.result
            try await run(store)
        }
        running = task
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func run(_ store: WatchStore) async throws {
        await checkPermissions()
        var kinds: Set<HealthKind> = []
        for kind in memory.on where await writer.permission(for: kind) == .allowed { kinds.insert(kind) }
        guard !kinds.isEmpty else { return }
        var positions = try positions(store)
        try store.rewind(.health, to: kinds.map { positions[$0, default: 0] }.min()!)
        let known = store.knownWatch?.device
        let device = HealthDevice(name: known?.name, software: known?.firmware)
        var failure: (any Error)?
        while true {
            try Task.checkCancellation()
            kinds.formIntersection(memory.on)
            guard !kinds.isEmpty else { break }
            let changes = Self.batch(try store.pending(.health, limit: Self.changesPerFetch))
            guard let through = changes.last?.number else { break }

            // Workouts first and one by one: a locked phone may not take them, and the rest need not wait for that.
            for change in changes {
                guard kinds.contains(.workouts), change.number > positions[.workouts, default: 0],
                      case .activity(let id) = change.item else { continue }
                var plan = HealthPlan(store: store, kinds: kinds, positions: positions)
                guard let workout = try plan.workout(id, change.number) else { continue }
                do {
                    try await writer.write([.workout(workout)], from: device)
                } catch {
                    try Task.checkCancellation()
                    kinds.remove(.workouts)
                    failure = error
                    break
                }
                try plan.commit()
                wrote()
            }

            var plan = HealthPlan(store: store, kinds: kinds, positions: positions)
            try plan.add(changes)
            if !plan.items.isEmpty {
                try await writer.write(plan.items, from: device)
                wrote()
            }
            try plan.commit()
            for kind in kinds { positions[kind] = max(positions[kind, default: 0], through) }
            try save(positions, in: store)
            try store.confirm(.health, through: through)
        }
        if let failure { throw failure }
    }

    /// The oldest changes that make a few hundred things to write.
    private static func batch(_ changes: [Change]) -> ArraySlice<Change> {
        var samples = 0, days: Set<Int> = []
        for (index, change) in changes.enumerated() {
            switch change.item {
            case .samples(let metric, let hour):
                if metric.isDayTotal { days.insert(hour / 24) } else { samples += 60 }
            case .day(let day): days.insert(day.daysSince1970)
            case .night: samples += 30
            case .activity: samples += 100
            }
            if samples + 200 * days.count >= 600 { return changes[...index] }
        }
        return changes[...]
    }

    private func wrote() {
        memory.lastWritten = now()
        save()
    }

    private func positions(_ store: WatchStore) throws -> [HealthKind: Int] {
        let kept = try store.value(for: Self.positionsKey)
            .flatMap { try? JSONDecoder().decode([String: Int].self, from: Data($0.utf8)) } ?? [:]
        return Dictionary(uniqueKeysWithValues: kept.compactMap { name, number in
            HealthKind(rawValue: name).map { ($0, number) }
        })
    }

    private func save(_ positions: [HealthKind: Int], in store: WatchStore) throws {
        let named = Dictionary(uniqueKeysWithValues: positions.map { ($0.key.rawValue, $0.value) })
        try store.set(String(decoding: try JSONEncoder().encode(named), as: UTF8.self), for: Self.positionsKey)
    }

    private func save() {
        // Lost only if the disk is full; then the next launch shows an older state.
        try? settings.set(try? JSONEncoder().encode(memory), for: Self.memoryKey)
    }
}
