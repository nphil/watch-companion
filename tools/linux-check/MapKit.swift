@_exported import CoreLocation
@_exported import Foundation

public struct MKCoordinateSpan: Sendable {
    public var latitudeDelta: Double, longitudeDelta: Double
    public init(latitudeDelta: Double, longitudeDelta: Double) {
        (self.latitudeDelta, self.longitudeDelta) = (latitudeDelta, longitudeDelta)
    }
}

public struct MKCoordinateRegion: Sendable {
    public var center: CLLocationCoordinate2D, span: MKCoordinateSpan
    public init(center: CLLocationCoordinate2D, span: MKCoordinateSpan) { (self.center, self.span) = (center, span) }
}

open class MKLocalSearchCompletion: NSObject {
    public var title: String { "" }
    public var subtitle: String { "" }
}

@MainActor public protocol MKLocalSearchCompleterDelegate: AnyObject {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter)
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error)
}

@MainActor open class MKLocalSearchCompleter: NSObject {
    public struct ResultType: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let address = ResultType(rawValue: 1), pointOfInterest = ResultType(rawValue: 2)
        public static let physicalFeature = ResultType(rawValue: 4)
    }

    public weak var delegate: (any MKLocalSearchCompleterDelegate)?
    public var resultTypes = ResultType()
    public var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                           span: MKCoordinateSpan(latitudeDelta: 0, longitudeDelta: 0))
    public var queryFragment = ""
    public var results: [MKLocalSearchCompletion] { [] }
    public func cancel() {}
}

open class MKMapItem: NSObject {
    public var location: CLLocation { fatalError() }
    public var name: String? { nil }
}

public struct MKError: Error {
    public enum Code: Sendable { case unknown, serverFailure, loadingThrottled, placemarkNotFound }
    public var code: Code
}

open class MKLocalSearch: NSObject {
    open class Request: NSObject {
        public override init() {}
        public init(completion: MKLocalSearchCompletion) {}
        public var naturalLanguageQuery: String?
        public var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                                               span: MKCoordinateSpan(latitudeDelta: 0, longitudeDelta: 0))
    }

    open class Response: NSObject {
        public var mapItems: [MKMapItem] { [] }
    }

    public init(request: Request) {}
    @MainActor public func start() async throws -> Response { fatalError() }
}
