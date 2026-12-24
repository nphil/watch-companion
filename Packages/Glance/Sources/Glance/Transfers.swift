import Foundation

/// Something on its way to the watch.
public struct Transfer: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case app, map, route, workout }

    public var kind: Kind
    public var id: String
    public var name: String

    public init(_ kind: Kind, id: String, name: String) { (self.kind, self.id, self.name) = (kind, id, name) }
}

/// How far it is.
public enum TransferPhase: Equatable, Sendable {
    case moving(Double)
    /// Cut off, or the watch is away. It goes on by itself.
    case waiting
    case done, failed
}

/// What the Lock Screen shows of it.
public struct TransferState: Codable, Hashable, Sendable {
    public enum Stage: String, Codable, Sendable { case moving, waiting, done, failed }

    public var stage: Stage
    public var share: Double
    /// Nil while it is not known.
    public var minutesLeft: Int?

    public init(_ stage: Stage, share: Double, minutesLeft: Int? = nil) {
        (self.stage, self.share, self.minutesLeft) = (stage, share, minutesLeft)
    }
}

/// Which transfer the Lock Screen shows, from when on, and what it says. One at a time: they also go one by one.
public struct TransferPlan: Sendable {
    public enum Act: Equatable, Sendable {
        case start(Transfer, TransferState)
        case update(TransferState)
        /// Nil: it was stopped, and leaves at once.
        case end(TransferState?)
    }

    /// Shorter ones are over before anybody has put the iPhone away.
    static let worth: TimeInterval = 20
    /// The speed is known after so long.
    static let trial: TimeInterval = 3
    static let window: TimeInterval = 30
    static let least: TimeInterval = 2
    /// After a start of the app it takes a moment until it knows again what is on its way.
    public static let patience: TimeInterval = 20

    private var paces: [Transfer: [(time: Date, share: Double)]] = [:]
    private var shown: (transfer: Transfer, state: TransferState, time: Date)?
    private var resumed: Date?

    public init() {}

    public var isShowing: Bool { shown != nil }

    /// `canStart`: iOS lets an app begin only while it is in front. `leaves`: it is about to go, so a transfer whose
    /// speed is not known yet counts as a long one.
    public mutating func take(_ transfers: [(transfer: Transfer, phase: TransferPhase)], now: Date, canStart: Bool,
                              leaves: Bool = false) -> Act? {
        for (transfer, phase) in transfers {
            guard case .moving(let share) = phase else { paces[transfer] = nil; continue }
            var pace = paces[transfer] ?? []
            // It began again.
            if let last = pace.last, share < last.share { pace = [] }
            if pace.last?.share != share { pace.append((now, share)) }
            while pace.count > 2, now.timeIntervalSince(pace[1].time) > Self.window { pace.removeFirst() }
            paces[transfer] = pace
        }
        paces = paces.filter { kept in transfers.contains { $0.transfer == kept.key } }
        if let shown { return follow(shown.transfer, transfers.first { $0.transfer == shown.transfer }?.phase, now) }
        guard canStart else { return nil }
        for (transfer, phase) in transfers {
            guard case .moving(let share) = phase else { continue }
            let left = left(transfer, now)
            guard left.map({ $0 >= Self.worth }) ?? (leaves && share < 1) else { continue }
            let state = state(share, left)
            shown = (transfer, state, now)
            return .start(transfer, state)
        }
        return nil
    }

    /// The Lock Screen still shows this one from before the app was ended.
    public mutating func resume(_ transfer: Transfer, _ state: TransferState, now: Date) {
        (shown, resumed) = ((transfer, state, now), now)
    }

    private mutating func follow(_ transfer: Transfer, _ phase: TransferPhase?, _ now: Date) -> Act? {
        guard let shown else { return nil }
        let state: TransferState
        switch phase {
        case nil:
            if let resumed, now.timeIntervalSince(resumed) < Self.patience { return nil }
            self.shown = nil
            return .end(nil)
        case .done, .failed:
            self.shown = nil
            return .end(TransferState(phase == .done ? .done : .failed, share: phase == .done ? 1 : shown.state.share))
        case .waiting: state = TransferState(.waiting, share: shown.state.share)
        case .moving(let share):
            state = self.state(share, left(transfer, now))
            if shown.state.stage == .moving, now.timeIntervalSince(shown.time) < Self.least { return nil }
        }
        guard state != shown.state else { return nil }
        self.shown = (transfer, state, now)
        return .update(state)
    }

    private func state(_ share: Double, _ left: TimeInterval?) -> TransferState {
        TransferState(.moving, share: (share * 100).rounded(.down) / 100, minutesLeft: left.map { max(1, Int(($0 / 60).rounded(.up))) })
    }

    /// Seconds, at the speed of the last half minute.
    private func left(_ transfer: Transfer, _ now: Date) -> TimeInterval? {
        guard let pace = paces[transfer], let first = pace.first, let last = pace.last else { return nil }
        let time = now.timeIntervalSince(first.time), way = last.share - first.share
        guard time >= Self.trial, way > 0 else { return nil }
        return (1 - last.share) / way * time
    }
}
