import Foundation
import ScreenData

/// One widget, as iOS counts its reloads.
public enum GlanceKind: String, CaseIterable, Sendable {
    case today, sleep, watch, energy, heart
}

extension Glance {
    /// A reading passes for now for so many minutes. After that it stands with its time.
    public static let fresh = 30.0
    /// The battery changes by a few percent a day.
    static let batteryFresh = 1440.0
    /// From here on a newer night could be known, so the old one stands with its day.
    static let nightFresh = 20 * 60.0

    public static func isOld(_ minute: Double, at now: Double) -> Bool { now - minute > fresh }
    public func isBatteryOld(at now: Double) -> Bool { battery.map { now - $0.minute > Self.batteryFresh } ?? false }
    public func isNightOld(at now: Double) -> Bool {
        switch night {
        case .slept(let night): now - night.end > Self.nightFresh
        case .notWorn(let day): now - Double(day * Clock.day) > Double(Clock.day)
        case nil: false
        }
    }

    /// When a widget has to look different although no news came: its words grow old, and the ring turns on.
    public func moments(_ kind: GlanceKind, from now: Double) -> [Double] {
        func soon(_ minutes: [Double?]) -> [Double] {
            let nextDay = Double(Clock.day(of: now) + 1) * Double(Clock.day)
            return [now] + Set(minutes.compactMap(\.self).filter { $0 > now } + [nextDay]).sorted()
        }
        func ages(_ reading: Reading?) -> Double? { reading.map { $0.minute + Self.fresh + 1 } }
        switch kind {
        case .today:
            let turns = (1...16).map { now + Double($0) * 30 }
            return soon(turns + [ages(main?.reading), ages(heart), ages(steps), ages(stress)])
        case .sleep:
            guard case .slept(let night) = night else { return soon([]) }
            return soon([night.end + Self.nightFresh + 1])
        case .watch: return soon([battery.map { $0.minute + Self.batteryFresh + 1 }])
        case .energy: return soon([ages(energy)])
        case .heart: return soon([ages(heart)])
        }
    }

    /// What to do with a new state. iOS allows a widget some forty to seventy reloads a day.
    public enum Step: Equatable, Sendable {
        /// Nothing anybody would see.
        case rest
        case wait(until: Date)
        case show(Set<GlanceKind>)
    }

    static let pause: TimeInterval = 15 * 60

    /// Compares with what the widgets show, so that small steps add up. A night is there once a day and does not wait.
    public static func step(from shown: Glance?, to new: Glance, now: Date) -> Step {
        guard let shown else { return .show(Set(GlanceKind.allCases)) }
        var kinds: Set<GlanceKind> = []
        func moved(_ measure: Measure, by least: Int) -> Bool {
            switch (shown.reading(measure), new.reading(measure)) {
            case (nil, nil): false
            case (let a?, let b?): b.minute - a.minute >= fresh - 5 || (b.minute != a.minute && abs(b.value - a.value) >= least)
            default: true
            }
        }
        let energy = moved(.energy, by: 3), heart = moved(.heart, by: 10)
        if energy { kinds.insert(.energy) }
        if heart { kinds.insert(.heart) }
        if energy || heart || moved(.stress, by: 15) || moved(.steps, by: 500) || shown.doing.count != new.doing.count {
            kinds.insert(.today)
        }
        let isNight = !shown.shows(new.night)
        if isNight { kinds.formUnion([.sleep, .today]) }
        if shown.battery?.percent != new.battery?.percent || shown.battery?.daysLeft != new.battery?.daysLeft
            || (new.battery?.minute ?? 0) - (shown.battery?.minute ?? 0) >= batteryFresh / 2 { kinds.insert(.watch) }
        guard !kinds.isEmpty else { return .rest }
        let next = shown.written + pause
        // A clock set back must not hold everything up.
        return isNight || now >= next || now < shown.written ? .show(kinds) : .wait(until: next)
    }

    /// Kept nights are in whole minutes, so they are compared by what one sees.
    private func shows(_ other: Night?) -> Bool {
        switch (night, other) {
        case (nil, nil): true
        case (.notWorn(let a), .notWorn(let b)): a == b
        case (.slept(let a), .slept(let b)):
            abs(a.start - b.start) < 1 && abs(a.end - b.end) < 1 && abs(a.asleep - b.asleep) < 1 && a.score == b.score
                && a.stages.count == b.stages.count
        default: false
        }
    }
}
