import MapKit
import Observation
import Outland
import Trails

/// Places by their name, as Apple's maps know them, while someone types.
@MainActor
@Observable
final class PlaceSearch: NSObject {
    private(set) var found: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .physicalFeature]
    }

    /// `land`: what the map shows. Places near it come first.
    func type(_ text: String, near land: TrailRegion?) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            completer.cancel()
            return found = []
        }
        if let land { completer.region = land.region }
        completer.queryFragment = text
    }

    /// The best one for a name, near the land given if there is one. Nil when nothing is called so.
    static func find(_ name: String, near land: TrailRegion?) async throws -> (place: MapPlace, name: String)? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        if let land { request.region = land.region }
        do {
            guard let item = try await MKLocalSearch(request: request).start().mapItems.first else { return nil }
            let place = item.location.coordinate
            return (MapPlace(latitude: place.latitude, longitude: place.longitude), item.name ?? name)
        } catch let error as MKError where error.code == .placemarkNotFound {
            return nil
        } catch {
            throw AroundFailure.noConnection
        }
    }

    /// Where one of them is. Nil without a connection.
    func place(_ chosen: MKLocalSearchCompletion) async -> MapPlace? {
        let answer = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: chosen)).start()
        return (answer?.mapItems.first?.location.coordinate).map { MapPlace(latitude: $0.latitude, longitude: $0.longitude) }
    }
}

extension PlaceSearch: @MainActor MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) { found = completer.results }
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) { found = [] }
}

extension TrailRegion {
    var region: MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: middle.latitude, longitude: middle.longitude),
                           span: MKCoordinateSpan(latitudeDelta: north - south, longitudeDelta: east - west))
    }

    init(_ region: MKCoordinateRegion) {
        let up = region.span.latitudeDelta / 2, across = region.span.longitudeDelta / 2
        self.init(south: region.center.latitude - up, west: region.center.longitude - across,
                  north: region.center.latitude + up, east: region.center.longitude + across)
    }
}

extension MapPlace {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
