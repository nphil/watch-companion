import Foundation
import WatchLink

/// A route file from any service or app, told apart by what is in it, never by its name: GPX, TCX, KML, KMZ, GeoJSON.
public enum RouteReader {
    /// Files come from anywhere, and reading one must not take more memory than a phone gives. Also for what a KMZ
    /// unpacks to.
    static let sizeLimit = 60_000_000

    /// Nil for anything broken, cut off or without a line of at least two points.
    public static func route(_ data: Data) -> Route? {
        guard data.count <= sizeLimit else { return nil }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return KMZ.kml(data).flatMap(KML.route) }
        // A byte order mark and blanks stand before the first sign.
        switch data.prefix(1024).first(where: { ![0xEF, 0xBB, 0xBF, 0xFE, 0xFF, 0, 9, 10, 13, 32].contains($0) }) {
        case UInt8(ascii: "{"): return GeoJSON.route(data)
        case UInt8(ascii: "<"):
            switch XMLWalk.root(data) {
            case "gpx": return GPX.route(data)
            case "TrainingCenterDatabase": return TCX.route(data)
            case "kml": return KML.route(data)
            default: return nil
            }
        default: return nil
        }
    }
}
