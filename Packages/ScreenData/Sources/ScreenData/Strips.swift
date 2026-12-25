import Foundation
import WatchData

/// One quantity along the way, as many values as the page draws. They share their places with the moments, so one finger
/// means one place in all of them.
public struct Strip: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable, CaseIterable {
        case heart, speed, height, cadence, power, temperature
    }

    public var kind: Kind
    /// Nil where there was nothing to say: a stop, a pause, no reading. Speed is in metres a second.
    public var values: [Float?]
    /// The lowest and the highest, as they are written at the strip.
    public var low: Double, high: Double
    /// What its height stands for. Wider than that for what hardly changes: it stays a quiet line in the middle.
    public var scale: ClosedRange<Double>
    /// The effort of each value; only for the heart.
    public var efforts: [Effort]
    /// How steep the way is at each value, 0.1 for 10 %; only for heights along a way.
    public var slopes: [Double]

    public var id: Kind { kind }

    /// `least`: so much fills the height at least.
    init(kind: Kind, values: [Float?], low: Double, high: Double, least: Double = 0, efforts: [Effort] = [], slopes: [Double] = []) {
        (self.kind, self.values, self.low, self.high) = (kind, values, low, high)
        let air = max(least - (high - low), 0) / 2
        scale = low - air...high + air
        (self.efforts, self.slopes) = (efforts, slopes)
    }

    /// The value at a place, 0 to 1. Nil in a gap.
    public func value(at share: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        return values[Int((min(max(share, 0), 1) * Double(values.count - 1)).rounded())].map(Double.init)
    }

    static let count = 240
}

/// Where every point of a recording lies along the page: by distance where there is a way, else by time. Worked out
/// once, for every strip.
struct TrackLine {
    /// Seconds since the first point.
    var seconds: [Double]
    /// Metres along the way, carried forward where a point has none; empty without distances.
    var metres: [Double]
    /// Counts up after every pause or hole: nothing is measured across one.
    var parts: [Int]
    /// Seconds paused between the start and each point.
    var paused: [Double]
    /// Where pauses begin along the page, 0 to 1.
    var breaks: [Double]
    /// Where each point lies along the page, 0 to 1.
    var shares: [Double]

    init(_ track: Track, pauses: [DateInterval], byDistance: Bool) {
        let count = track.count
        (seconds, metres, parts, paused, breaks, shares) = ([], [], [], [], [], [])
        guard count > 1 else { return }
        seconds.reserveCapacity(count)
        parts.reserveCapacity(count)
        paused.reserveCapacity(count)
        let first = track.time(at: 0).timeIntervalSince1970
        let stops = pauses.map { ($0.start.timeIntervalSince1970 - first, $0.end.timeIntervalSince1970 - first) }
            .sorted { $0.0 < $1.0 }
        let hasMetres = (0..<count).contains { track.distance(at: $0) != nil }
        if hasMetres { metres.reserveCapacity(count) }
        var part = 0, stop = 0, stopped = 0.0, last = 0.0, far = 0.0
        var pauseStarts: [Int] = []
        for i in 0..<count {
            let time = track.time(at: i).timeIntervalSince1970 - first
            var isBroken = i > 0 && time - last > 30
            // A pause that ended or began between the last point and this one.
            while stop < stops.count, stops[stop].0 < time {
                let (from, to) = stops[stop]
                stopped += max(0, min(to, time) - max(from, last))
                if to > time { break }
                isBroken = i > 0
                stop += 1
            }
            if isBroken { part += 1; pauseStarts.append(i - 1) }
            if hasMetres {
                far = track.distance(at: i).map { max($0, far) } ?? far
                metres.append(far)
            }
            seconds.append(time)
            parts.append(part)
            paused.append(stopped)
            last = time
        }
        let whole = byDistance ? far : last
        guard whole > 0 else { return }
        shares = (byDistance ? metres : seconds).map { $0 / whole }
        breaks = pauseStarts.map { shares[$0] }
    }

    /// Metres a second around each point, over some 25 seconds and never across a pause. Nil while standing.
    func speeds(standing: Double) -> [Float?] {
        guard !metres.isEmpty else { return [] }
        var out = [Float?](repeating: nil, count: seconds.count)
        var from = 0, to = 0
        for i in seconds.indices {
            while parts[from] != parts[i] || seconds[i] - seconds[from] > 12 { from += 1 }
            to = max(to, i)
            while to + 1 < seconds.count, parts[to + 1] == parts[i], seconds[to + 1] - seconds[i] <= 12 { to += 1 }
            let time = seconds[to] - seconds[from]
            guard time >= 5 else { continue }
            let speed = (metres[to] - metres[from]) / time
            if speed >= standing { out[i] = Float(speed) }
        }
        return out
    }
}

/// The readings of one quantity, gathered into the places of a strip.
struct Bins {
    var sums = [Float](repeating: 0, count: Strip.count)
    var numbers = [Int](repeating: 0, count: Strip.count)
    /// A point lay here, with or without a reading.
    var seen = [Bool](repeating: false, count: Strip.count)
    private var any = false

    static func place(_ share: Double) -> Int { min(Int(share * Double(Strip.count)), Strip.count - 1) }

    mutating func add(_ value: Float?, at i: Int) {
        seen[i] = true
        guard let value else { return }
        sums[i] += value
        numbers[i] += 1
        any = true
    }

    /// Nil without a single reading. Places no point fell into are filled from their neighbours.
    func values(filling: Bool) -> [Float?]? {
        guard any else { return nil }
        var out: [Float?] = (0..<Strip.count).map { numbers[$0] > 0 ? sums[$0] / Float(numbers[$0]) : nil }
        guard filling else { return out }
        var last: Int?
        for i in 0..<Strip.count where seen[i] {
            if let last, i - last > 1, let a = out[last], let b = out[i] {
                for between in last + 1..<i { out[between] = a + (b - a) * Float(between - last) / Float(i - last) }
            }
            last = i
        }
        return out
    }
}
