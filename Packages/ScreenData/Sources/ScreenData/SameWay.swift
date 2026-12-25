import Foundation
import WatchStore

/// The same way walked before: it starts at the same place, is as long, and runs along the same line. Which way round
/// does not matter.
public enum SameWay {
    static let startWithin = 200.0, lengthWithin = 0.1, pointsWithin = 60.0, share = 0.8

    /// The ids of `others` that are the way `line` is. Cheap tests first: a thousand ways take a few milliseconds.
    public static func matches(_ line: [ActivityWay.Position], among others: [ActivityWay]) -> [String] {
        guard line.count > 1 else { return [] }
        let flat = Flat(line[0])
        let here = line.map(flat.place)
        let length = Self.length(here)
        // Some 60 points of this way are enough to tell.
        let every = max(1, here.count / 60)
        let thinned = stride(from: 0, to: here.count, by: every).map { here[$0] } + [here[here.count - 1]]
        return others.compactMap { other in
            guard other.line.count > 1, apart(flat.place(other.line[0]), here[0]) <= startWithin else { return nil }
            let there = other.line.map(flat.place)
            guard abs(Self.length(there) - length) <= length * lengthWithin else { return nil }
            var missed = thinned.count - Int((Double(thinned.count) * share).rounded(.up))
            for point in thinned where !isNear(point, there) {
                missed -= 1
                if missed < 0 { return nil }
            }
            return other.id
        }
    }

    /// Metres east and north of a place nearby: good enough over a walk.
    private struct Flat {
        var origin: ActivityWay.Position
        var east: Double

        init(_ origin: ActivityWay.Position) {
            self.origin = origin
            east = 111_320 * cos(origin.latitude * .pi / 180)
        }

        func place(_ position: ActivityWay.Position) -> (x: Double, y: Double) {
            ((position.longitude - origin.longitude) * east, (position.latitude - origin.latitude) * 111_320)
        }
    }

    private static func apart(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func length(_ line: [(x: Double, y: Double)]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + apart($1.0, $1.1) }
    }

    private static func isNear(_ point: (x: Double, y: Double), _ line: [(x: Double, y: Double)]) -> Bool {
        let near = pointsWithin * pointsWithin
        for i in 1..<line.count {
            let a = line[i - 1], b = line[i]
            let dx = b.x - a.x, dy = b.y - a.y, square = dx * dx + dy * dy
            let along = square > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / square, 0), 1) : 0
            let x = a.x + dx * along - point.x, y = a.y + dy * along - point.y
            if x * x + y * y <= near { return true }
        }
        return false
    }
}

/// How this way went every time, this one among them, the newest first.
public struct WayHistory: Equatable, Sendable {
    public struct Time: Equatable, Sendable, Identifiable {
        public var id: String
        public var day: Int
        /// Minutes.
        public var length: Double
    }

    public var times: [Time]
    /// The activity of the open page.
    public var current: String

    public var best: Double { times.map(\.length).min() ?? 0 }
    public var usual: Double {
        let sorted = times.map(\.length).sorted()
        return sorted.isEmpty ? 0 : (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
    /// Minutes of this activity.
    public var own: Double { times.first { $0.id == current }?.length ?? 0 }
}
