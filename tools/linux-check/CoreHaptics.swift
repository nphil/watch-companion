// Stand-in for Apple's CoreHaptics: only what the app uses.
import Foundation

public let CHHapticTimeImmediate = 0.0

public final class CHHapticEngine {
    public struct Hardware { public var supportsHaptics: Bool }
    public static func capabilitiesForHardware() -> Hardware { Hardware(supportsHaptics: false) }
    public var playsHapticsOnly = false
    public var isAutoShutdownEnabled = false
    public var resetHandler: @Sendable () -> Void = {}
    public init() throws {}
    public func start(completionHandler: (@Sendable (Error?) -> Void)?) {}
    public func makePlayer(with pattern: CHHapticPattern) throws -> any CHHapticPatternPlayer { throw CocoaError(.featureUnsupported) }
}

public protocol CHHapticPatternPlayer: AnyObject {
    func start(atTime: Double) throws
}

public final class CHHapticPattern {
    public init(events: [CHHapticEvent], parameters: [CHHapticEventParameter]) throws {}
}

public final class CHHapticEvent {
    public enum EventType { case hapticTransient }
    public init(eventType: EventType, parameters: [CHHapticEventParameter], relativeTime: Double) {}
}

public final class CHHapticEventParameter {
    public enum ID { case hapticIntensity, hapticSharpness }
    public init(parameterID: ID, value: Float) {}
}
