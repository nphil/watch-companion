import Foundation
import WatchStore

/// Times on the watch's own clock, in minutes since 1970 as that clock showed them. A day always has 1440 of them:
/// when the clocks change, one hour is empty or one is written twice, and every time keeps its place on the ring.
public enum Clock {
    public static let day = 1440

    public static func minute(_ utc: Int, offset: Int) -> Double { Double(utc + offset) / 60 }

    public static func day(of minute: Double) -> Int { Int((minute / 1440).rounded(.down)) }

    /// Minutes since midnight.
    public static func ofDay(_ minute: Double) -> Double { minute - Double(day(of: minute)) * 1440 }

    /// A date that shows this time when it is written in GMT.
    public static func date(_ minute: Double) -> Date { Date(timeIntervalSince1970: minute * 60) }
}

/// How far the watch's clock was from UTC, and when: it follows the person across time zones.
public struct ClockOffsets: Equatable, Sendable {
    var points: [(time: Int, offset: Int)]
    var otherwise: Int

    /// `points` in UTC seconds and minutes, as the store keeps them; `otherwise` in seconds.
    public init(_ points: [Point], otherwise: Int) {
        var kept: [(time: Int, offset: Int)] = []
        for point in points where kept.last?.offset != Int(point.value) * 60 {
            kept.append((point.time, Int(point.value) * 60))
        }
        self.points = kept
        self.otherwise = otherwise
    }

    public func offset(at utc: Int) -> Int {
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].time <= utc { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? points[low - 1].offset : points.first?.offset ?? otherwise
    }

    public func minute(_ utc: Int) -> Double { Clock.minute(utc, offset: offset(at: utc)) }

    public static func == (a: Self, b: Self) -> Bool {
        a.otherwise == b.otherwise && a.points.elementsEqual(b.points) { $0 == $1 }
    }
}
