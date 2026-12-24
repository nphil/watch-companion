@_exported import Foundation

public struct CLLocationCoordinate2D: Sendable {
    public var latitude: Double { 0 }
    public var longitude: Double { 0 }
    public init(latitude: Double, longitude: Double) {}
}

open class CLLocation: NSObject, @unchecked Sendable {
    public init(coordinate: CLLocationCoordinate2D, altitude: Double, horizontalAccuracy: Double,
                verticalAccuracy: Double, course: Double, speed: Double, timestamp: Date) {}
    public var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: 0, longitude: 0) }
    public var horizontalAccuracy: Double { 0 }
}

public struct CLLocationUpdate: Sendable {
    public var location: CLLocation? { nil }
    public var authorizationDenied: Bool { false }
    public var authorizationDeniedGlobally: Bool { false }
    public var authorizationRestricted: Bool { false }
    public var accuracyLimited: Bool { false }
    public static func liveUpdates() -> AsyncStream<CLLocationUpdate> { AsyncStream { $0.finish() } }
}
