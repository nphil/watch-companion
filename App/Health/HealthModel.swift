import AppCore
import Foundation
import HealthKit
import Observation
import UIKit
import WatchStore

/// What the Apple Health page shows and does.
@MainActor
@Observable
final class HealthModel {
    static let shared = HealthModel()

    /// False where iOS keeps no Health data, as on some managed devices: the page offers nothing then.
    let isAvailable = HKHealthStore.isHealthDataAvailable()
    /// The kinds this watch has data for, in the order shown.
    private(set) var kinds: [HealthKind] = []
    private(set) var on: Set<HealthKind> = []
    private(set) var lastWritten: Date?
    /// Switched on, but not allowed in iOS's settings.
    private(set) var refused: Set<HealthKind> = []
    private var countsFloors = true

    @ObservationIgnored private let service = HealthService(settings: Settings(), writer: HealthKitWriter())

    private init() {
        Task { await refresh() }
    }

    func name(of kind: HealthKind) -> String {
        kind == .steps && !countsFloors ? "Steps" : kind.name
    }

    /// Switching on the first kind asks iOS, about all of them; then what is stored already is written.
    func set(_ kind: HealthKind, isOn: Bool) {
        guard isAvailable else { return }
        // The switch moves at once.
        if isOn { on.insert(kind) } else { on.remove(kind) }
        Task {
            await service.set(kind, isOn: isOn)
            await refresh()
            if isOn { send() }
        }
    }

    /// Writes what Health lacks. Call after every sync, and when the app comes to the front; it also runs in the
    /// background.
    func send() {
        guard isAvailable else { return }
        Task {
            if UIApplication.shared.applicationState == .active { await service.askAboutUnasked() }
            await withBackgroundTime("health") { [service] in
                guard await !service.snapshot.on.isEmpty, let store = await Self.store() else { return }
                do {
                    try await service.send(from: store)
                } catch is CancellationError {
                    // Time ran out; the rest goes next time.
                } catch {
                    let code = error as NSError
                    await LinkModel.shared.journal.note("Health: \(error)", .problem,
                                                        live: "Health: \(code.domain) \(code.code)")
                }
            }
            await refresh()
        }
    }

    /// The watch's store, once it is open.
    private static func store() async -> WatchStore? {
        _ = await LinkModel.shared.homeSource()
        return await LinkModel.shared.read { $0 }
    }

    /// Also for when the page appears: what is allowed can be changed in iOS's settings.
    func refresh() async {
        await service.checkPermissions()
        let now = await service.snapshot
        (on, refused, lastWritten) = (now.on, now.refused, now.lastWritten)
        guard await Self.store() != nil,
              let capabilities = await LinkModel.shared.read({ try $0.capabilities() }) else { return }
        kinds = HealthKind.available(in: capabilities)
        countsFloors = capabilities.contains("floors_day")
    }
}
