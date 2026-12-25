// Only what the app uses.
@_exported import Foundation

public let AVAudioSessionInterruptionTypeKey = "type"

public final class AVAudioSession: NSObject, @unchecked Sendable {
    public struct Category: Sendable { public static let playback = Category() }
    public struct CategoryOptions: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let duckOthers = CategoryOptions(rawValue: 2)
    }
    public struct SetActiveOptions: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let notifyOthersOnDeactivation = SetActiveOptions(rawValue: 1)
    }
    public enum InterruptionType: UInt, Sendable { case ended, began }
    public static let interruptionNotification = Notification.Name("interruption")
    public class func sharedInstance() -> AVAudioSession { AVAudioSession() }
    public var outputVolume: Float { 1 }
    public func setCategory(_ category: Category, options: CategoryOptions = []) throws {}
    public func setActive(_ isActive: Bool, options: SetActiveOptions = []) throws {}
}

public final class AVAudioPlayer: NSObject {
    public var numberOfLoops = 0
    public var isPlaying: Bool { false }
    public init(contentsOf url: URL) throws {}
    public func play() -> Bool { true }
    public func stop() {}
}
