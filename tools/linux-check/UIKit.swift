@_exported import Foundation

public struct ImageResource: Hashable, Sendable {
    public static let pickerWatch = ImageResource()
}
public typealias CFData = NSData
public final class CGDataProvider { public init?(data: CFData) {} }
public final class CGColorSpace { public init?(name: String) {}; public static let sRGB = "sRGB" }
public struct CGBitmapInfo: Sendable { public init(rawValue: UInt32) {} }
public enum CGColorRenderingIntent: Sendable { case defaultIntent }
public final class CGImage: Sendable {
    public init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace,
                 bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool,
                 intent: CGColorRenderingIntent) {}
    public var alphaInfo: CGImageAlphaInfo { .none }
}
public enum CGImageAlphaInfo: UInt32, Sendable { case none, premultipliedLast, noneSkipFirst, noneSkipLast, last }

open class UIImage: NSObject, @unchecked Sendable {
    public convenience init(resource: ImageResource) { self.init() }
    public convenience init?(contentsOfFile path: String) { nil }
    public convenience init(cgImage: CGImage) { self.init() }
    open var cgImage: CGImage? { nil }
    open func pngData() -> Data? { nil }
    open func jpegData(compressionQuality: CGFloat) -> Data? { nil }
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
    public var isProtectedDataAvailable: Bool { true }
    open var applicationState: State { .active }
    open func beginBackgroundTask(
        withName name: String?, expirationHandler handler: (@MainActor @Sendable () -> Void)? = nil
    ) -> UIBackgroundTaskIdentifier { .invalid }
    open func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
    open func open(_ url: URL) async -> Bool { false }
}

public struct UIBackgroundTaskIdentifier: Equatable, Sendable {
    public static let invalid = UIBackgroundTaskIdentifier()
}

// In Foundation on Apple's systems.
public func clock_gettime_nsec_np(_ clock: Int32) -> UInt64 { 0 }
public final class NSFileCoordinator: NSObject {
    public struct ReadingOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let forUploading = ReadingOptions(rawValue: 1)
    }
    public func coordinate(readingItemAt url: URL, options: ReadingOptions, error: UnsafeMutablePointer<NSError?>?,
                           byAccessor reader: (URL) -> Void) {}
}
