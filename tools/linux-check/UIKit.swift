@_exported import Foundation

public struct ImageResource: Hashable, Sendable {
    public static let pickerWatch = ImageResource()
}
open class UIImage: NSObject, @unchecked Sendable {
    public convenience init(resource: ImageResource) { self.init() }
}

@MainActor open class UIDevice: NSObject {
    nonisolated public override init() {}
    public class var current: UIDevice { UIDevice() }
    open var name: String { "" }
    open var model: String { "" }
}

@MainActor open class UIApplication: NSObject {
    public enum State: Int { case active, inactive, background }
    nonisolated public override init() {}
    public class var shared: UIApplication { UIApplication() }
    open var applicationState: State { .active }
    open func beginBackgroundTask(
        withName name: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)? = nil
    ) -> UIBackgroundTaskIdentifier { .invalid }
    open func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
}

public struct UIBackgroundTaskIdentifier: Equatable, Sendable {
    public static let invalid = UIBackgroundTaskIdentifier()
}

// In Foundation on Apple's systems.
public func clock_gettime_nsec_np(_ clock: Int32) -> UInt64 { 0 }
