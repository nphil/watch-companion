import Foundation
import WatchData

// What the page of one activity says about the whole way: stops, the climbs, and what its full map draws.

/// Where the person stood: the watch paused, or it did not move.
public struct Stop: Equatable, Sendable, Identifiable {
    /// When it began, a minute of the watch's clock.
    public var start: Double
    public var seconds: Double
    public var place: Place

    public var id: Double { start }
    /// Worth a mark on the map.
    public var isBreak: Bool { seconds >= 180 }

    public init(start: Double, seconds: Double, place: Place) {
        (self.start, self.seconds, self.place) = (start, seconds, place)
    }
}

extension Place {
    /// Over the ground, to a place nearby.
    public func metres(to other: Place) -> Double { FlatPlace(self).metres(self, other) }
}

/// The longest climb of a way, without a drop of more than a few metres on it. Metres.
public struct Climb: Equatable, Sendable {
    public var gain: Double
    public var length: Double

    public init(gain: Double, length: Double) { (self.gain, self.length) = (gain, length) }

    /// `heights` and `metres` (along the way) match each other. Nil without a climb of more than 50 m.
    public static func longest(heights: [Double], metres: [Double]) -> Climb? {
        let dip = 15.0
        var best: Climb?
        guard let first = heights.first else { return nil }
        var low = first, lowAt = metres[0], peak = first, peakAt = metres[0]
        func take() {
            guard peak - low > (best?.gain ?? 50) else { return }
            best = Climb(gain: peak - low, length: max(peakAt - lowAt, 0))
        }
        for (height, at) in zip(heights, metres) {
            if height > peak { (peak, peakAt) = (height, at) }
            if peak - height > dip {
                take()
                (low, lowAt, peak, peakAt) = (height, at, height, at)
            } else if peak - low <= dip, height <= low + 2 {
                // The flat way to the foot of a climb is not part of it.
                (low, lowAt, peak, peakAt) = (min(low, height), at, height, at)
            }
        }
        take()
        return best
    }
}

/// Metres east and north of a place nearby: good enough over a walk.
struct FlatPlace {
    var origin: Place
    private var east: Double

    init(_ origin: Place) {
        self.origin = origin
        east = 111_320 * cos(origin.latitude * .pi / 180)
    }

    func point(_ place: Place) -> (x: Double, y: Double) {
        ((place.longitude - origin.longitude) * east, (place.latitude - origin.latitude) * 111_320)
    }

    func metres(_ a: Place, _ b: Place) -> Double {
        let (p, q) = (point(a), point(b))
        return hypot(p.x - q.x, p.y - q.y)
    }
}

private func zip<A, B>(_ a: A?, _ b: B?) -> (A, B)? { a.flatMap { a in b.map { (a, $0) } } }

extension Stop {
    /// One position of a recording, `time` in seconds.
    struct Fix {
        var time: Double
        var place: Place
        /// Metres walked until here, as the watch counted them.
        var distance: Double?
    }

    /// Where the watch paused, and where it hardly moved: less than 12 m from where it was in half a minute, and next
    /// to nothing counted as walked. Those a minute apart at one place are one. Under half a minute is no stop. Times in seconds, in order.
    static func spans(_ fixes: [Fix], pauses: [(from: Double, to: Double)]) -> [(from: Double, to: Double, place: Place)] {
        guard fixes.count > 1 else { return [] }
        let flat = FlatPlace(fixes[0].place)
        var found: [(from: Double, to: Double, place: Place)] = []
        var a = 0, b = 0
        var open: (from: Double, to: Double, place: Place)?
        for (i, fix) in fixes.enumerated() {
            while fix.time - fixes[a].time > 15 { a += 1 }
            b = max(b, i)
            while b + 1 < fixes.count, fixes[b + 1].time - fix.time <= 15 { b += 1 }
            let walked = zip(fixes[b].distance, fixes[a].distance).map { $0 - $1 } ?? 0
            let isStill = fixes[b].time - fixes[a].time >= 15 && flat.metres(fixes[a].place, fixes[b].place) < 12
                && walked < 0.5 * (fixes[b].time - fixes[a].time) + 5
            if isStill {
                open = open.map { ($0.from, fix.time, $0.place) } ?? (fix.time, fix.time, fix.place)
            } else if let done = open {
                found.append(done)
                open = nil
            }
            // A hole in the recording without a way across it.
            if i + 1 < fixes.count, fixes[i + 1].time - fix.time > 30, flat.metres(fix.place, fixes[i + 1].place) < 40 {
                found.append((fix.time, fixes[i + 1].time, fix.place))
            }
        }
        if let open { found.append(open) }
        var next = 0
        for pause in pauses.sorted(by: { $0.from < $1.from }) {
            while next + 1 < fixes.count, fixes[next + 1].time <= pause.from { next += 1 }
            found.append((pause.from, pause.to, fixes[next].place))
        }
        var merged: [(from: Double, to: Double, place: Place)] = []
        for span in found.sorted(by: { $0.from < $1.from }) {
            if let last = merged.last, span.from - last.to < 60, flat.metres(last.place, span.place) < 40 {
                merged[merged.count - 1].to = max(last.to, span.to)
            } else {
                merged.append(span)
            }
        }
        return merged.filter { $0.to - $0.from >= 30 }
    }
}

extension ActivityPage {
    /// The colours of pace, from quiet to accent.
    public static let paceShades = 5

    /// One colour number for each value of the strip of this kind: the effort of the heart, how steep the way is
    /// (`Effort`), or how fast it went (0 to `paceShades` - 1). Where nothing was read the number before goes on.
    /// Empty without that strip.
    public func shades(_ kind: Strip.Kind) -> [Int] {
        strips.first { $0.kind == kind }.map(Self.shades) ?? []
    }

    public static func shades(of strip: Strip) -> [Int] {
        switch strip.kind {
        case .heart: return strip.efforts.map(\.rawValue)
        case .height: return strip.slopes.map { Effort(slope: $0).rawValue }
        default:
            let span = max(strip.high - strip.low, 0.001)
            var last = 0
            return strip.values.map { value in
                if let value {
                    let share = min(max((Double(value) - strip.low) / span, 0), 1)
                    last = min(Int(share * Double(paceShades)), paceShades - 1)
                }
                return last
            }
        }
    }

    /// The way cut where its colour changes, the pieces gathered by colour. Without shades it is one piece of colour 0.
    public func wayPieces(shades: [Int]) -> [Int: [[Place]]] {
        let count = moments.count
        guard count > 1 else { return [:] }
        func shade(_ i: Int) -> Int {
            shades.isEmpty ? 0 : shades[min(Int((Double(i) + 0.5) / Double(count - 1) * Double(shades.count)), shades.count - 1)]
        }
        var pieces: [Int: [[Place]]] = [:]
        var run: [Place] = [], current = shade(0)
        for i in 0..<count {
            guard let place = moments[i].place else { continue }
            run.append(place)
            // The colour of a stretch is that of where it starts.
            if i + 1 < count, shade(i) != current {
                if run.count > 1 { pieces[current, default: []].append(run) }
                run = [place]
                current = shade(i)
            }
        }
        if run.count > 1 { pieces[current, default: []].append(run) }
        return pieces
    }

    /// Every mile or kilometre of the way, `unit` metres apart, with its number.
    public func marks(unit: Double) -> [(number: Int, place: Place)] {
        guard metres > unit else { return [] }
        return (1...Int(metres / unit)).compactMap { number in
            let at = Double(number) * unit
            // A mark on the very end would hide the sign there.
            guard at < metres - unit * 0.15, let place = moment(at: at / metres)?.place else { return nil }
            return (number, place)
        }
    }

    /// Which marks to show, every first, second, fifth and so on: so that at most 12 of those in sight show, and next
    /// ones stand at least 40 points apart. Nil for none.
    public static func markStep(inSight: [Int], pointsApart: Double) -> Int? {
        for step in [1, 2, 5, 10, 25, 50, 100] {
            if inSight.count(where: { $0 % step == 0 }) <= 12, pointsApart * Double(step) >= 40 { return step }
        }
        return nil
    }

    /// The highest place of a way with more than 100 m of climb.
    public var highestPoint: (place: Place, metres: Double)? {
        guard (facts.climb ?? row.climb ?? 0) > 100,
              let top = moments.filter({ $0.place != nil && $0.elevation != nil }).max(by: { $0.elevation! < $1.elevation! })
        else { return nil }
        return (top.place!, facts.highest ?? top.elevation!)
    }

    /// Whether it ended where it began, within 60 m.
    public var endsAtStart: Bool {
        guard let first = route.first, let last = route.last else { return false }
        return first.metres(to: last) <= 60
    }
}
