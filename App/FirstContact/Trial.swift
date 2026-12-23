import Foundation
import Observation
import UIKit
import WatchLink

/// The things this test build must prove. Each one ticks itself off when it really happens.
@MainActor
@Observable
final class Trial {
    enum Check: String, CaseIterable, Codable, Identifiable {
        case connect, battery, files, notification, range, airplane, restart

        var id: Self { self }
    }

    private(set) var passed: [Check: Date] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(passed), forKey: "trial") }
    }

    @ObservationIgnored private var wasOpened = false
    @ObservationIgnored private var isAfterRestart = false
    @ObservationIgnored private var awaited: Check?
    @ObservationIgnored private var lostAt = Date.distantPast
    @ObservationIgnored private var lastPhase = LinkKeeper.Phase.idle

    init() {
        let saved = UserDefaults.standard.data(forKey: "trial")
        passed = saved.flatMap { try? JSONDecoder().decode([Check: Date].self, from: $0) } ?? [:]
    }

    var next: Check? { Check.allCases.first { passed[$0] == nil } }

    func pass(_ check: Check) {
        if passed[check] == nil { passed[check] = .now }
    }

    func startOver() { passed = [:] }

    /// The phone's start time tells a restart of the phone from a restart of the app.
    func launched() {
        let start = Date.now.addingTimeInterval(-Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1e9)
        let before = UserDefaults.standard.object(forKey: "phoneStart") as? Date
        isAfterRestart = before.map { start.timeIntervalSince($0) > 30 } ?? false
        UserDefaults.standard.set(start, forKey: "phoneStart")
    }

    func opened() { wasOpened = true }

    func link(is phase: LinkKeeper.Phase) {
        defer { lastPhase = phase }
        switch phase {
        case .ready:
            pass(.connect)
            // A link we dropped ourselves is back within seconds and proves nothing.
            if let awaited, lostAt.timeIntervalSinceNow < -8 { pass(awaited) }
            awaited = nil
            // Only counts when the watch came back before anyone opened the app.
            if isAfterRestart, !wasOpened { pass(.restart) }
        case .radioOff:
            if lastPhase == .ready || lastPhase == .connecting { (awaited, lostAt) = (.airplane, .now) }
        case .connecting:
            if lastPhase == .ready { (awaited, lostAt) = (.range, .now) }
        case .idle, .opening, .introducing:
            break
        }
    }

    func batteryWasRead() { pass(.battery) }
    func filesWereFetched() { pass(.files) }
}
