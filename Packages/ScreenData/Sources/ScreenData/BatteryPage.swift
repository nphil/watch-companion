import Foundation
import WatchStore

/// The watch's battery since it was last charged.
public struct BatteryPage: Equatable, Sendable {
    /// When charging ended.
    public var charged: Double
    /// One level every six hours or so, the last one now.
    public var levels: [Level]
    /// When it will be empty at the use so far.
    public var empty: Double
    /// Percent a day.
    public var dailyUse: Double
    /// Light on the solar cell on each day since the charge, 0 to 1; empty without such a cell.
    public var light: [Double]

    public struct Level: Equatable, Sendable {
        public var minute: Double
        public var percent: Double
    }

    public var now: Level { levels.last! }
    public var daysLeft: Int { Int(((empty - now.minute) / 1440).rounded()) }
}

extension Pages {
    /// Nil until there are three days without a charge that used something.
    public func battery() throws -> BatteryPage? {
        guard let last = try store.latest(.battery) else { return nil }
        let from = last.time - 90 * 86400
        let points = try store.samples(.battery, from: from, to: last.time + 1)
        // The newest rise ends the last charge.
        var start = 0
        for i in points.indices.dropFirst() where points[i].value > points[i - 1].value + 2 { start = i }
        let since = Array(points[start...])
        guard let first = since.first, last.time - first.time >= 3 * 86400, first.value - last.value >= 1 else { return nil }
        let offsets = try offsets(days: first.time / 86400..<last.time / 86400 + 1)
        let days = Double(last.time - first.time) / 86400
        let use = (first.value - last.value) / days
        let every = max(1, Int((days * 4).rounded(.up)))
        var levels: [BatteryPage.Level] = []
        for i in 0...every {
            let time = first.time + (last.time - first.time) * i / every
            let point = since.last { $0.time <= time } ?? first
            levels.append(.init(minute: offsets.minute(time), percent: point.value))
        }
        let now = offsets.minute(last.time)
        let firstDay = Clock.day(of: offsets.minute(first.time)), lastDay = Clock.day(of: now)
        var light = [Double](repeating: 0, count: lastDay - firstDay + 1)
        let solar = try store.samples(.solar, from: first.time, to: last.time + 1)
        if !solar.isEmpty {
            var sums = [Double](repeating: 0, count: light.count)
            for point in solar {
                let day = Clock.day(of: offsets.minute(point.time)) - firstDay
                if sums.indices.contains(day) { sums[day] += point.value }
            }
            let most = sums.max() ?? 0
            light = most > 0 ? sums.map { $0 / most } : []
        } else {
            light = []
        }
        return BatteryPage(charged: offsets.minute(first.time), levels: levels, empty: now + last.value / use * 1440,
                           dailyUse: use, light: light)
    }
}
