import Foundation

/// When to read the watch without being asked: it can keep quiet about new data, and then a day would reach Apple Health
/// and Home Assistant only when someone opens the app. Asked while the watch has the app awake anyway.
public struct SyncPace: Sendable {
    private static let hour = 3600.0
    /// After one that did not get through.
    private static let pause = 900.0
    /// A gap in the link that is shorter changes nothing worth a sync.
    private static let gap = 600.0

    private var tried = Date.distantPast

    public init() {}

    /// Whether to read the watch because it is back. At the edge of the range it came back 34 times in one hour, and with
    /// every sync the watch wrote new files.
    public static func isDue(afterGap last: Date?, now: Date) -> Bool {
        !(0..<gap).contains(now.timeIntervalSince(last ?? .distantPast))
    }

    /// Whether to start one now. A yes counts as a try. A time ahead of now is from before the clock was set back.
    public mutating func isDue(last: Date?, now: Date) -> Bool {
        guard !(0..<Self.hour).contains(now.timeIntervalSince(last ?? .distantPast)),
              !(0..<Self.pause).contains(now.timeIntervalSince(tried)) else { return false }
        tried = now
        return true
    }
}
