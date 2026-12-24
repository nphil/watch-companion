import Foundation
import ScreenData

extension Glance {
    /// How far back the ring reaches.
    public static let past = 21 * 60.0

    /// What the store knows. Nil when it holds no reading. `battery` is the level the app heard last, and when.
    public init?(_ pages: Pages, battery: Reading?) throws {
        let ring = try pages.ring(around: nil, keeping: Ring(), isNew: true)
        guard let newest = ring.range?.upperBound else { return nil }
        func last(_ measure: Measure) -> Reading? {
            ring.last(measure, after: newest - Self.past).map { Reading(Int($0.value.rounded()), at: $0.minute) }
        }
        (heart, energy, stress) = (last(.heart), last(.energy), last(.stress))
        steps = ring.daySoFar(at: newest).map { Reading($0.steps, at: newest) }
        bars = Self.bars(ring, energy == nil ? .heart : .energy, upTo: newest)
        doing = ring.doing(from: newest - Self.past, to: newest).map { [$0.start.rounded(), $0.end.rounded()] }
        night = Self.night(ring, Clock.day(of: newest))
        self.battery = try Self.battery(pages.battery(), battery)
    }

    private static func bars(_ ring: Ring, _ measure: Measure, upTo newest: Double) -> Bars {
        let end = (newest / Bars.length).rounded(.up) * Bars.length, start = end - Double(Bars.count) * Bars.length
        let heights = (0..<Bars.count).map { index -> UInt8 in
            let from = start + Double(index) * Bars.length
            let found = stride(from: from + 2, to: min(from + Bars.length, newest + 1), by: 5).compactMap {
                ring.value(measure, at: $0)
            }
            guard !found.isEmpty else { return Bars.nothing }
            return UInt8((measure.height(found.reduce(0, +) / Float(found.count)) * 100).rounded())
        }
        return Bars(measure: measure, start: start, heights: heights)
    }

    /// The newest night of the last days, or that the watch was not worn.
    private static func night(_ ring: Ring, _ today: Int) -> Night? {
        for day in [today, today - 1, today - 2] {
            switch ring.night(of: day) {
            case .slept(let night): return .slept(night)
            case .notWorn: return .notWorn(day: day)
            case .none: continue
            }
        }
        return nil
    }

    private static func battery(_ page: BatteryPage?, _ heard: Reading?) -> Battery? {
        guard let heard, heard.minute >= page?.now.minute ?? 0 else {
            return page.map { Battery(percent: Int($0.now.percent), daysLeft: $0.daysLeft, minute: $0.now.minute) }
        }
        return Battery(percent: heard.value, daysLeft: page?.daysLeft, minute: heard.minute)
    }
}
