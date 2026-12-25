import CoreLocation
import Foundation
import Outland
import WatchLink

/// What making maps needs from outside, so that made-up data can stand in for it.
struct MapAround: Sendable {
    typealias Place = @Sendable () async throws -> (latitude: Double, longitude: Double)
    /// Makes the map of the ground around there and puts it on the shelf, telling the share done on the way.
    typealias Make = @Sendable (_ latitude: Double, _ longitude: Double,
                                _ share: @escaping @Sendable (Double) -> Void) async throws -> Void

    /// One reading of where this iPhone is.
    var place: Place
    var make: Make
    /// Which maps show the land along a route, and where one is missing.
    var land: @Sendable (Route) async -> RouteLand

    /// The iPhone's own.
    static func real(_ shelf: MapShelf) -> MapAround {
        MapAround(place: PhoneSpot.read) { latitude, longitude, share in
            try await shelf.make(around: MapPlace(latitude: latitude, longitude: longitude), progress: share)
        } land: { route in
            await land(along: route, on: shelf)
        }
    }

    @concurrent
    private static func land(along route: Route, on shelf: MapShelf) async -> RouteLand { shelf.land(along: route) }
}

/// Why there is no map around here.
enum AroundFailure: Error, Equatable {
    case notAllowed, noPlace, unknownPlace, noConnection, noData, tooLarge, stopped, other

    init(_ error: any Error) {
        switch error {
        case let failure as AroundFailure: self = failure
        case AreaError.unreachable: self = .noConnection
        case AreaError.nothingThere: self = .noData
        case AreaError.tooLarge: self = .tooLarge
        default: self = .other
        }
    }

    /// What the row says.
    var words: String {
        switch self {
        case .notAllowed: "Location not allowed"
        case .noConnection: "No connection"
        case .noData: "Not enough data here"
        case .unknownPlace: "Place not found"
        case .noPlace, .tooLarge, .stopped, .other: "Try again"
        }
    }

    /// What the journal says: the reason, never a place.
    var reason: String {
        switch self {
        case .notAllowed: "location not allowed"
        case .noPlace: "no location"
        case .unknownPlace: "unknown place"
        case .noConnection: "no connection"
        case .noData: "not enough data"
        case .tooLarge: "too large"
        case .stopped: "stopped by iOS"
        case .other: "failed"
        }
    }
}

/// Where this iPhone is: one reading, good to about 100 m. iOS asks for the permission the first time.
enum PhoneSpot {
    /// The question for the permission is part of it.
    private static let wait = Duration.seconds(60)

    @Sendable static func read() async throws -> (latitude: Double, longitude: Double) {
        try await withThrowingTaskGroup(of: (latitude: Double, longitude: Double)?.self) { group in
            group.addTask { try await first() }
            group.addTask {
                try await Task.sleep(for: wait)
                return nil
            }
            defer { group.cancelAll() }
            guard let spot = try await group.next() ?? nil else { throw AroundFailure.noPlace }
            return spot
        }
    }

    private static func first() async throws -> (latitude: Double, longitude: Double)? {
        for try await update in CLLocationUpdate.liveUpdates() {
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                throw AroundFailure.notAllowed
            }
            // With precise location switched off it never gets better, and a rough place will do.
            guard let location = update.location, location.horizontalAccuracy >= 0,
                  location.horizontalAccuracy <= 200 || update.accuracyLimited else { continue }
            return (location.coordinate.latitude, location.coordinate.longitude)
        }
        return nil
    }
}
