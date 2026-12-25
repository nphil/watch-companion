import Foundation

/// How hard a trail is, worked out from its length and its climb alone: nobody rated it, and nothing in it says that a
/// path is steep, wet or narrow.
public enum TrailGrade: String, Codable, CaseIterable, Sendable {
    case easy, moderate, hard, veryHard

    /// The rule of the U.S. National Park Service at Shenandoah: the root of twice the climb in feet times the miles. What it
    /// calls moderate and moderately strenuous is one here.
    init(metres: Double, up: Double) {
        self = switch (2 * up * 3.28084 * metres / 1609.344).squareRoot() {
        case ..<50: .easy
        case ..<150: .moderate
        case ..<200: .hard
        default: .veryHard
        }
    }
}

/// The heights along a trail from its start to its end, and what it takes to walk it that way.
public struct TrailProfile: Equatable, Sendable {
    public struct Height: Equatable, Sendable {
        /// Metres along the line.
        public var at: Double
        /// Metres above the sea.
        public var metres: Double

        public init(at: Double, metres: Double) { (self.at, self.metres) = (at, metres) }
    }

    /// In the order of the line, from 0 to its length.
    public let heights: [Height]
    /// Metres climbed and lost, without the bumps below 3 m that heights from the air are full of.
    public let up: Double, down: Double
    public let highest: Double, lowest: Double
    /// Walking, without a rest.
    public let seconds: Double
    public let grade: TrailGrade

    public var metres: Double { heights.last?.at ?? 0 }

    /// `heights`: from 0 to the length of the line, two at least.
    public init(_ heights: [Height]) {
        self.heights = heights
        var (up, down) = (0.0, 0.0), turn = heights.first?.metres ?? 0, (low, high) = (turn, turn), isRising: Bool?
        for height in heights.lazy.map(\.metres) {
            (low, high) = (min(low, height), max(high, height))
            // A slope counts once it is 3 m high, and until the ground has gone 3 m the other way.
            switch isRising {
            case nil: if abs(height - turn) >= Self.bump { isRising = height > turn } else { continue }
            case true?: if height <= turn - Self.bump { isRising = false } else if height <= turn { continue }
            case false?: if height >= turn + Self.bump { isRising = true } else if height >= turn { continue }
            }
            if height > turn { up += height - turn } else { down += turn - height }
            turn = height
        }
        (self.up, self.down, highest, lowest) = (up, down, high, low)
        let metres = heights.last?.at ?? 0
        // What signposts in the Alps are made with (DIN 33466): 4 km, 300 m up or 500 m down an hour, and the lesser of
        // the two counts half.
        let along = metres / 4000, over = up / 300 + down / 500
        seconds = (max(along, over) + min(along, over) / 2) * 3600
        grade = TrailGrade(metres: metres, up: up)
    }

    static let bump = 3.0

    /// From the end to the start.
    public func reversed() -> TrailProfile {
        TrailProfile(heights.reversed().map { Height(at: metres - $0.at, metres: $0.metres) })
    }

    /// To the end and back again.
    public func thereAndBack() -> TrailProfile {
        TrailProfile(heights + heights.reversed().dropFirst().map { Height(at: 2 * metres - $0.at, metres: $0.metres) })
    }
}
