import Foundation

/// How the ring moves by itself: a critically damped spring from where it is, at the speed it has, to a target.
/// Times in seconds, places in minutes.
public struct Glide: Equatable, Sendable {
    public let target: Double
    private let distance: Double
    private let push: Double
    private let rate: Double

    public init(from: Double, to target: Double, velocity: Double = 0, response: Double) {
        self.init(from: from, to: target, velocity: velocity, rate: 2 * .pi / response)
    }

    private init(from: Double, to target: Double, velocity: Double, rate: Double) {
        self.target = target
        self.rate = rate
        distance = from - target
        push = velocity + rate * distance
    }

    /// Let go at a speed (minutes a second): it runs out and rests on five minutes, or on the newest reading.
    public static func release(from: Double, velocity: Double, within range: ClosedRange<Double>) -> Glide {
        let time = 0.325
        let end = from + velocity * time
        let target = end >= range.upperBound - 5 ? range.upperBound
            : min(max((end / 5).rounded() * 5, range.lowerBound), range.upperBound)
        // Pulled past an end, it springs back instead of running out.
        guard range.contains(from) else { return Glide(from: from, to: target, velocity: velocity / 4, response: 0.38) }
        return Glide(from: from, to: target, velocity: velocity, rate: 1 / time)
    }

    public func place(at time: Double) -> Double { target + (distance + push * time) * exp(-rate * time) }

    public func isOver(at time: Double) -> Bool {
        let left = abs(place(at: time) - target)
        return time > 1 / rate && left < 0.15 && abs(place(at: time + 0.008) - place(at: time)) < 0.05
    }

    /// Past the end the ring gives less and less, an hour and a half at the most.
    public static func rubber(_ over: Double, span: Double = 90) -> Double {
        (1 - 1 / (abs(over) * 0.55 / span + 1)) * span * (over < 0 ? -1 : 1)
    }
}
