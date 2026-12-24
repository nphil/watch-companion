import WatchData

/// Planned training: steps to go through, some of them repeated. It belongs to no brand: the app keeps and edits it,
/// a brand makes the file its watch takes from it.
public struct Workout: Codable, Equatable, Sendable {
    /// What a watch takes at most, where a repeat counts as one step beside those in it.
    public static let mostSteps = 50

    public struct Step: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case warmUp, go, recover, rest, coolDown }

        public enum Length: Codable, Equatable, Sendable {
            case time(seconds: Int)
            case distance(metres: Int)
            /// Until the lap button is pressed.
            case lap
        }

        public enum Target: Codable, Equatable, Sendable {
            case free
            /// Heart rate zone 1 to 5.
            case zone(Int)
            /// Between two speeds, in metres a second.
            case pace(slow: Double, fast: Double)
        }

        public var kind: Kind
        public var length: Length
        public var target: Target

        public init(_ kind: Kind, _ length: Length, _ target: Target = .free) {
            (self.kind, self.length, self.target) = (kind, length, target)
        }
    }

    /// One step, or some that are done several times. Repeats are never nested.
    public enum Part: Codable, Equatable, Sendable {
        case step(Step)
        case repeated(times: Int, steps: [Step])
    }

    public static let times = 2...99

    public var name: String
    public var sport: Sport
    public var parts: [Part]

    public init(name: String, sport: Sport, parts: [Part]) {
        (self.name, self.sport, self.parts) = (name, sport, parts)
    }

    /// How many of `mostSteps` it takes.
    public var stepCount: Int {
        parts.reduce(0) { count, part in
            switch part {
            case .step: count + 1
            case .repeated(_, let steps): count + steps.count + 1
            }
        }
    }

    /// The steps in the order they are done, repeats drawn out.
    public var drawnOut: [Step] {
        parts.flatMap { part in
            switch part {
            case .step(let step): [step]
            case .repeated(let times, let steps): Array([[Step]](repeating: steps, count: times).joined())
            }
        }
    }

    // MARK: Totals

    /// A sum over the whole workout. An estimate where it rests on an assumed pace.
    public struct Total: Equatable, Sendable {
        public var value: Double
        public var isEstimate: Bool

        public init(value: Double, isEstimate: Bool) { (self.value, self.isEstimate) = (value, isEstimate) }
    }

    /// Seconds. Nil when a step ends by the lap button.
    public var time: Total? {
        var total = Total(value: 0, isEstimate: false)
        for step in drawnOut {
            switch step.length {
            case .time(let seconds): total.value += Double(seconds)
            case .distance(let metres):
                total.value += Double(metres) / (step.target.speed ?? sport.easySpeed)
                if step.target.speed == nil { total.isEstimate = true }
            case .lap: return nil
            }
        }
        return total
    }

    /// Metres. Nil unless every step says how far: by distance, or by time at a pace.
    public var distance: Total? {
        var metres = 0.0
        for step in drawnOut {
            switch (step.length, step.target.speed) {
            case (.distance(let far), _): metres += Double(far)
            case (.time(let seconds), let speed?): metres += Double(seconds) * speed
            default: return nil
            }
        }
        return Total(value: metres, isEstimate: false)
    }

    /// Whether how far says more than how long.
    public var isByDistance: Bool {
        drawnOut.allSatisfy { if case .distance = $0.length { true } else { false } }
    }

    // MARK: Shape

    /// One step as a picture draws it.
    public struct Bar: Equatable, Sendable {
        /// Of the whole time, 0 to 1.
        public var share: Double
        /// How hard, 1 to 5.
        public var effort: Int
    }

    /// The steps drawn out. One that ends by the lap button is drawn as five minutes.
    public var bars: [Bar] {
        let seconds = drawnOut.map { step -> Double in
            switch step.length {
            case .time(let seconds): Double(seconds)
            case .distance(let metres): Double(metres) / (step.target.speed ?? sport.easySpeed)
            case .lap: 300
            }
        }
        let whole = max(seconds.reduce(0, +), 1)
        return zip(drawnOut, seconds).map { Bar(share: $1 / whole, effort: effort(of: $0)) }
    }

    /// How hard a step is, 1 to 5.
    public func effort(of step: Step) -> Int {
        switch step.target {
        case .zone(let zone): return min(max(zone, 1), 5)
        case .pace:
            let share = (step.target.speed ?? 0) / sport.easySpeed
            return share < 0.9 ? 1 : share < 1.05 ? 2 : share < 1.15 ? 3 : share < 1.3 ? 4 : 5
        case .free:
            return switch step.kind {
            case .go: 4
            case .warmUp, .coolDown: 2
            case .recover, .rest: 1
            }
        }
    }
}

extension Workout.Step.Target {
    /// The middle of a pace target.
    public var speed: Double? {
        if case .pace(let slow, let fast) = self, slow + fast > 0 { (slow + fast) / 2 } else { nil }
    }
}

extension Sport {
    /// An easy pace of the sport in metres a second, where a time or a distance has to be guessed.
    public var easySpeed: Double {
        switch self {
        case .running: 2.8
        case .cycling: 5.5
        case .rowing: 2.5
        default: 1.3
        }
    }
}
