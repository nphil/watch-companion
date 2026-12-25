import Foundation

/// The measures of the small ring in widgets: a day under a mark at the top, for one size. Angles in radians, clockwise from
/// the top; places in points from the ring's centre.
public struct RingLayout: Equatable, Sendable {
    public let size: Double
    public var radius: Double { size / 2 }
    /// Where the longest bar may end and where bars begin.
    public var outer: Double { radius - 4 }
    public var depth: Double { radius * 0.21 }
    public var inner: Double { outer - depth }
    public var window: Double { size * 0.175 }
    /// The round window's centre is this far to the right of the ring's centre and as far above it.
    public var windowPlace: Double { radius + 6 - window }

    public init(size: Double) { self.size = size }

    /// How far from the mark a moment is, in radians clockwise, while `shown` is under it.
    public static func turn(of minute: Double, shown: Double) -> Double { (minute - shown) / 1440 * 2 * .pi }

    /// Height of a bar over the start of the bars.
    public func length(_ value: Double) -> Double { 2 + value * (depth - 4) }
}
