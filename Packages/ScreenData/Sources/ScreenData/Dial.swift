import Foundation

/// How the hours that have passed lie around a clock. On a clock of twelve hours the dial stands still and the hand goes
/// round; on the wheel a whole day turns under a mark at the top. After the mark there is always a gap: where the future is,
/// nothing is drawn.
public struct Dial: Equatable, Sendable {
    public var isWheel: Bool
    /// How many bars a full turn has.
    public var bars: Int

    public init(isWheel: Bool, bars: Int) { (self.isWheel, self.bars) = (isWheel, bars) }

    /// Minutes of one turn, those after the mark that stay empty, and those of one bar.
    public var span: Double { isWheel ? 1440 : 720 }
    public var gap: Double { isWheel ? 180 : 60 }
    public var step: Double { span / Double(bars) }
    /// The oldest minute that shows, counted back from the mark.
    public var reach: Double { span - gap }

    /// Where a moment lies while `shown` is under the mark, in radians clockwise from the top.
    public func angle(of minute: Double, shown: Double) -> Double {
        let turns = (isWheel ? minute - shown : minute) / span
        return (turns - turns.rounded(.down)) * 2 * .pi
    }

    /// Minutes that a finger moves by turning so far, clockwise. The wheel goes back when it is turned on.
    public func minutes(turned angle: Double) -> Double { (isWheel ? -1 : 1) * angle / (2 * .pi) * span }

    /// The moment at a place on the dial, the last time the mark was there. In the gap it is the one shown.
    public func moment(at angle: Double, shown: Double) -> Double {
        let back = back(to: angle / (2 * .pi) * span + (isWheel ? shown : 0), from: shown)
        return back > reach ? shown : shown - back
    }

    /// One bar: the stretch it stands for, and how strong it is drawn. The older the paler; at the far end, where the gap
    /// sweeps over them, they shrink and go.
    public struct Bar: Equatable, Sendable {
        public var start: Double
        public var strength: Double
        public var growth: Double
    }

    /// The bar at one of the places, counted clockwise from the top of the clock or from midnight on the wheel. Nil in the
    /// gap.
    public func bar(_ index: Int, shown: Double) -> Bar? {
        let back = back(to: Double(index) * step, from: shown)
        guard back <= reach else { return nil }
        let edge = Self.soft((reach - back) / (step * 2.2))
        let age = isWheel ? 0 : Self.soft((back - span * 0.45) / (span * 0.44))
        return Bar(start: ((shown - back) / step).rounded() * step, strength: (1 - 0.7 * age) * (0.25 + 0.75 * edge),
                   growth: isWheel ? 1 : 0.35 + 0.65 * edge)
    }

    /// The part of a stretch of time that shows, with room for round ends of so many minutes. Nil: too little.
    public func visible(from start: Double, to end: Double, shown: Double, cap: Double) -> ClosedRange<Double>? {
        let from = max(start, shown - reach), to = min(end, shown)
        guard to - from >= 4 else { return nil }
        return from + cap...max(from + cap, to - cap)
    }

    /// Minutes since the mark was at a place of the dial, less than one turn.
    private func back(to place: Double, from shown: Double) -> Double {
        let turns = (shown - place) / span
        return (turns - turns.rounded(.down)) * span
    }

    private static func soft(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }
}

/// Where the clock and its round window stand on a page: the window at the clock's shoulder, clear of it, so that the ring
/// stays whole.
public struct ClockPlace: Equatable, Sendable {
    public var size: Double
    /// The clock's middle.
    public var x: Double, y: Double
    /// Radius and middle of the round window.
    public var window: Double
    public var windowX: Double, windowY: Double

    /// `top`: what is free above. The page's title stands at the left there.
    public init(width: Double, height: Double, top: Double) {
        window = width < 360 ? 37 : 42
        size = min(width - 56, 0.41 * height, 352).rounded()
        let far = size / 2 + window + 8, across = min(width / 2 - 16 - window, far * 0.8)
        let up = (far * far - across * across).squareRoot()
        (x, y) = (width / 2, top + max(size / 2 + 52, up + window + 8))
        (windowX, windowY) = (x + across, y - up)
    }

    public var bottom: Double { y + size / 2 }
}

extension Ring {
    /// How tall the bar of a stretch is, 0 to 1. Nil where nothing was read.
    public func height(_ measure: Measure, from start: Double, to end: Double) -> Double? {
        var sum: Float = 0, count: Float = 0
        var minute = start
        while minute < end {
            if let value = reading(measure, at: minute) { (sum, count) = (sum + value, count + 1) }
            minute += Double(RingWeek.step)
        }
        return count == 0 ? nil : Double(measure.height(sum / count))
    }

    /// The nights that reach into a stretch of time.
    public func nights(from start: Double, to end: Double) -> [RingNight] {
        Set([start, end].map { Self.week(Clock.day(of: $0)) }).sorted().flatMap { weeks[$0]?.arcs ?? [] }
            .filter { $0.end > start && $0.start < end }
            .reduce(into: []) { list, night in if !list.contains(night) { list.append(night) } }
    }
}

extension Ring {
    /// A made-up morning up to a minute of its fourth day, for small pictures of a clock.
    public static func example(upTo minute: Double) -> Ring {
        var ring = Ring(), week = RingWeek(first: 0)
        for slot in 0..<min(Int(minute) / RingWeek.step, RingWeek.count) {
            let hour = Double(slot * RingWeek.step % 1440) / 60
            // Asleep, then up, then out for a walk from half past eight.
            let calm = hour < 6.5 ? 52 : 74, effort = hour > 8.5 ? 46 + 16 * sin(Double(slot) * 0.9) : 0
            week.heart[slot] = Float(Double(calm) + effort + 4 * sin(Double(slot) * 1.7))
        }
        ring.weeks = [0: week]
        ring.range = 0...minute
        return ring
    }
}
