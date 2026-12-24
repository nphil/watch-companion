import Foundation
import ScreenData

/// What the widgets show: the newest readings, small enough for one item of the Keychain. All times are minutes on the
/// watch's clock, and every reading has its own, so that an old one never passes for new.
public struct Glance: Codable, Equatable, Sendable {
    public struct Reading: Codable, Equatable, Sendable {
        public var value: Int
        public var minute: Double

        public init(_ value: Int, at minute: Double) { (self.value, self.minute) = (value, minute) }
    }

    /// The bars of the ring: one every twenty minutes, 0 to 100, for as far back as the ring reaches.
    public struct Bars: Codable, Equatable, Sendable {
        public static let length = 20.0
        static let count = 64
        static let nothing: UInt8 = 255

        public var measure: Measure
        /// When the first bar begins.
        public var start: Double
        var heights: Data

        public subscript(index: Int) -> Double? {
            guard heights.indices.contains(index), heights[index] != Self.nothing else { return nil }
            return Double(heights[index]) / 100
        }
        public var indices: Range<Int> { heights.indices }

        init(measure: Measure, start: Double, heights: [UInt8]) {
            (self.measure, self.start, self.heights) = (measure, start, Data(heights))
        }
    }

    public struct Battery: Codable, Equatable, Sendable {
        public var percent: Int
        /// Nil until the watch has been known for a few days.
        public var daysLeft: Int?
        public var minute: Double

        public init(percent: Int, daysLeft: Int?, minute: Double) {
            (self.percent, self.daysLeft, self.minute) = (percent, daysLeft, minute)
        }
    }

    public enum Night: Equatable, Sendable {
        case slept(NightOfDay.Slept)
        /// The watch lay somewhere. The day that night would have ended on.
        case notWorn(day: Int)
    }

    public var heart: Reading?
    public var energy: Reading?
    public var stress: Reading?
    /// Of the day its time is on.
    public var steps: Reading?
    public var bars: Bars?
    /// Activities on the ring, each as a start and an end.
    public var doing: [[Double]] = []
    public var night: Night?
    public var battery: Battery?
    /// When the app handed this over.
    public var written = Date.distantPast

    public init() {}

    public func reading(_ measure: Measure) -> Reading? {
        switch measure {
        case .heart: heart
        case .energy: energy
        case .stress: stress
        case .steps: steps
        }
    }

    /// The one number of the day: what is left of it. A watch without that gives its heart rate.
    public var main: (measure: Measure, reading: Reading)? {
        for measure in [Measure.energy, .heart, .steps] {
            if let reading = reading(measure) { return (measure, reading) }
        }
        return nil
    }

    /// The others, for beside it.
    public var others: [(measure: Measure, reading: Reading)] {
        let first = main?.measure
        return [Measure.heart, .stress, .steps].filter { $0 != first }.compactMap { measure in
            reading(measure).map { (measure, $0) }
        }
    }

    public var data: Data? { try? JSONEncoder().encode(self) }
    public init?(_ data: Data) {
        guard let glance = try? JSONDecoder().decode(Glance.self, from: data) else { return nil }
        self = glance
    }
}

extension Measure: Codable {}

extension Glance.Night: Codable {
    /// Whole minutes: a night is a few hundred bytes.
    private struct Kept: Codable {
        var start: Double, end: Double, asleep: Int, score: Int?
        /// Stage, and its start and end from the night's start, one after the other.
        var stages: [Int]
        var missing: Int?
    }

    public init(from decoder: any Decoder) throws {
        let kept = try decoder.singleValueContainer().decode(Kept.self)
        if let day = kept.missing {
            self = .notWorn(day: day)
            return
        }
        var stages: [Stretch<SleepStage>] = []
        for i in stride(from: 0, to: kept.stages.count - 2, by: 3) {
            guard let stage = SleepStage(rawValue: kept.stages[i]) else { continue }
            stages.append(Stretch(stage, kept.start + Double(kept.stages[i + 1]), kept.start + Double(kept.stages[i + 2])))
        }
        self = .slept(.init(start: kept.start, end: kept.end, stages: stages, asleep: Double(kept.asleep), score: kept.score))
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .notWorn(let day):
            try box.encode(Kept(start: 0, end: 0, asleep: 0, score: nil, stages: [], missing: day))
        case .slept(let night):
            func whole(_ minute: Double) -> Int { Int((minute - night.start).rounded()) }
            try box.encode(Kept(start: night.start, end: night.end, asleep: Int(night.asleep.rounded()), score: night.score,
                                stages: night.stages.flatMap { [$0.kind.rawValue, whole($0.start), whole($0.end)] }))
        }
    }
}
