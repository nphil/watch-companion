@_exported import Foundation

public struct CLLocationCoordinate2D: Sendable {
    public init(latitude: Double, longitude: Double) {}
}

open class CLLocation: NSObject, @unchecked Sendable {
    public init(coordinate: CLLocationCoordinate2D, altitude: Double, horizontalAccuracy: Double,
                verticalAccuracy: Double, course: Double, speed: Double, timestamp: Date) {}
}
