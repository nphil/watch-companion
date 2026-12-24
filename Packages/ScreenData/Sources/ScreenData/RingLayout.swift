import Foundation

/// The measures of the ring for one size, and what may show where. Angles in radians, clockwise from the top;
/// places in points from the ring's centre.
public struct RingLayout: Equatable, Sendable {
    public static let pieces = 16
    /// Minutes of one piece.
    public static let pieceLength = 90

    public let size: Double
    public var radius: Double { size / 2 }
    /// Where the longest bar may end and where bars begin.
    public var outer: Double { radius - 4 }
    public var depth: Double { radius * 0.21 }
    public var inner: Double { outer - depth }
    /// The band of sleep and activities.
    public var band: Double { inner - 12 }
    public static let bandWidth = 9.0
    public var sun: Double { band - 8 }
    public var names: Double { sun - 6 }
    public var barWidth: Double { max(2.6, outer * 2 * .pi / 144 * 0.52) }
    public var window: Double { size * 0.175 }
    /// The round window's centre is this far to the right of the ring's centre and as far above it.
    public var windowPlace: Double { radius + 6 - window }

    public init(size: Double) { self.size = size }

    public static func angle(of minute: Double) -> Double {
        (minute / 1440 - (minute / 1440).rounded(.down)) * 2 * .pi
    }

    /// How far from the mark a moment is, in radians clockwise, while `shown` is under it.
    public static func turn(of minute: Double, shown: Double) -> Double { (minute - shown) / 1440 * 2 * .pi }

    /// The day a piece shows while `shown` is under the mark. It changes behind the window, three hours ahead of the
    /// mark, where nobody sees it.
    public static func day(ofPiece piece: Int, shown: Double) -> Int {
        let middle = (Double(piece) + 0.5) * Double(pieceLength)
        return Int(((shown + 180 - middle) / 1440).rounded(.down))
    }

    /// Changes whenever some piece has to show another day.
    public static func step(shown: Double) -> Int {
        Int(((shown + 180 - 45) / Double(pieceLength)).rounded(.down))
    }

    /// Where the line of something on the band begins and ends, in minutes. Its round ends stay inside its own time, so
    /// two that follow each other never touch.
    public func line(from start: Double, to end: Double) -> ClosedRange<Double> {
        let cap = Self.bandWidth / 2 / band / (2 * .pi) * 1440, inset = max(min(cap, (end - start) / 2), 0)
        return start + inset...max(end - inset, start + inset)
    }

    /// Height of a bar over the start of the bars.
    public func length(_ value: Double) -> Double { 2 + value * (depth - 4) }

    /// Where the middle of an hour's name sits so that the corner nearest the ring lies on the line for names.
    public func namePlace(turn: Double, width: Double, height: Double) -> (x: Double, y: Double) {
        let x = sin(turn), y = -cos(turn)
        // The largest distance at which the whole box stays inside the circle.
        var low = 0.0, high = names
        for _ in 0..<12 {
            let middle = (low + high) / 2
            let far = hypot(abs(x) * middle + width / 2, abs(y) * middle + height / 2)
            if far <= names { low = middle } else { high = middle }
        }
        return (x * low, y * low)
    }

    public func showsName(x: Double, y: Double, width: Double, height: Double) -> Bool {
        if y < 0, abs(x) <= width / 2 + 10 { return false }
        let dx = max(abs(x - windowPlace) - width / 2, 0), dy = max(abs(y + windowPlace) - height / 2, 0)
        return hypot(dx, dy) > window + 12
    }

    /// The sign of a night or of a long activity, on the band; nil while the mark, the window or the day after it
    /// takes its place.
    public func signPlace(middle: Double, shown: Double) -> (x: Double, y: Double)? {
        let ahead = middle - shown
        guard ahead > -1240, ahead < 160 else { return nil }
        let turn = Self.turn(of: middle, shown: shown)
        let x = sin(turn) * band, y = -cos(turn) * band
        guard abs(x) > 14 || y > 0, hypot(x - windowPlace, y + windowPlace) > window + 22 else { return nil }
        return (x, y)
    }

    /// The moment at a place on the ring, or nil inside it.
    public func moment(x: Double, y: Double, shown: Double) -> Double? {
        guard hypot(x, y) > names - 30 else { return nil }
        var turn = atan2(x, -y)
        // Everything the ring shows lies before the mark, but for the three hours ahead of it.
        if turn > .pi / 4 { turn -= 2 * .pi }
        return shown + turn / (2 * .pi) * 1440
    }
}
