import ActivityKit
import AppCore
import Foundation
import Glance
import Observation
import Outland
import UIKit

/// Shows what is on its way to the watch on the Lock Screen while that takes long. It follows the same models as the
/// pages; `TransferPlan` decides.
@MainActor
final class Transfers {
    static let shared = Transfers()

    private var plan = TransferPlan()
    /// The ID of the one on the Lock Screen.
    private var activity: String?
    /// One change after the other reaches iOS.
    private var last: Task<Void, Never>?

    /// Without news for so long the watch is probably away.
    private static let patience: TimeInterval = 90
    private static let doneStays: TimeInterval = 10 * 60

    func start() {
        // iOS ended the app in the middle of one: go on with it.
        for (i, kept) in Activity<TransferAttributes>.activities.enumerated() {
            if i == 0, kept.activityState == .active || kept.activityState == .stale {
                activity = kept.id
                plan.resume(kept.attributes.transfer, kept.content.state, now: .now)
                Task {
                    // One that is gone by then was stopped.
                    try? await Task.sleep(for: .seconds(TransferPlan.patience + 1))
                    take()
                }
            } else {
                let id = kept.id
                next { await Self.end(id, nil, .immediate) }
            }
        }
        follow()
    }

    /// The app is about to go: a transfer that has only begun is shown from now on.
    func leaves() { take(leaves: true) }

    private func follow() {
        withObservationTracking { take() } onChange: {
            Task { @MainActor in Transfers.shared.follow() }
        }
    }

    private func take(leaves: Bool = false) {
        let canStart = UIApplication.shared.applicationState != .background
            && ActivityAuthorizationInfo().areActivitiesEnabled
        guard let act = plan.take(underWay, now: .now, canStart: canStart, leaves: leaves) else { return }
        switch act {
        case .start(let transfer, let state):
            // Where iOS refuses, this one goes without.
            activity = try? Activity.request(attributes: TransferAttributes(transfer: transfer), content: content(state)).id
        case .update(let state):
            guard let activity else { return }
            let content = content(state)
            next { await Self.update(activity, content) }
        case .end(let state):
            guard let activity else { return }
            self.activity = nil
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            let stays: ActivityUIDismissalPolicy = state == nil ? .immediate : .after(.now + Self.doneStays)
            next { await Self.end(activity, content, stays) }
        }
    }

    // An activity cannot be handed from one task to another, its ID can.

    @concurrent
    private static func update(_ id: String, _ content: ActivityContent<TransferState>) async {
        await Activity<TransferAttributes>.activities.first { $0.id == id }?.update(content)
    }

    @concurrent
    private static func end(_ id: String, _ content: ActivityContent<TransferState>?, _ stays: ActivityUIDismissalPolicy) async {
        await Activity<TransferAttributes>.activities.first { $0.id == id }?.end(content, dismissalPolicy: stays)
    }

    private func next(_ change: @escaping @Sendable () async -> Void) {
        let before = last
        last = Task {
            await before?.value
            await change()
        }
    }

    private func content(_ state: TransferState) -> ActivityContent<TransferState> {
        ActivityContent(state: state, staleDate: state.stage == .moving ? .now + Self.patience : nil)
    }

    private var underWay: [(transfer: Transfer, phase: TransferPhase)] {
        let link = LinkModel.shared
        let apps = link.apps.underWay.compactMap { app in
            Self.phase(app.button).map { (Transfer(.app, id: app.id, name: app.name), $0) }
        }
        let maps = link.apps.maps.compactMap { map in
            // One made here is named after where its owner is: that is nobody else's to read on the Lock Screen.
            Self.phase(map.state).map { (Transfer(.map, id: map.id, name: map.info.isOwn ? "Map around me" : map.info.name), $0) }
        }
        return apps + maps + Self.shelved(.route, link.routes) + Self.shelved(.workout, link.workouts)
    }

    private static func phase(_ button: AppButton?) -> TransferPhase? {
        switch button {
        case .moving(let share): .moving(share)
        case .waiting: .waiting
        case .installed: .done
        case .failed: .failed
        case .get, .update, nil: nil
        }
    }

    private static func phase(_ map: ShelfMap.State) -> TransferPhase? {
        switch map {
        case .sending(let share): .moving(share)
        case .waiting: .waiting
        case .onWatch: .done
        case .onPhone: nil
        }
    }

    private static func shelved<Item: Shelved>(_ kind: Transfer.Kind, _ model: ShelfModel<Item>)
        -> [(transfer: Transfer, phase: TransferPhase)] {
        (model.items ?? []).compactMap { item in
            phase(item, model.progress[item.id]).map { (Transfer(kind, id: item.id, name: item.name), $0) }
        }
    }

    private static func phase(_ item: some Shelved, _ share: Double?) -> TransferPhase? {
        if let share { return .moving(share) }
        return item.isWanted ? .waiting : item.failure != nil ? .failed : item.sentTo != nil ? .done : nil
    }
}
