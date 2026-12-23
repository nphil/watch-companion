import Foundation

/// The maker's store, asked by an app's ID and without a login, for the app's picture. An app that came from the
/// store has the same ID there as on the watch; one installed by hand is not known there.
public enum AppStore {
    private static let apps = "https://apps.garmin.com/api/appsLibraryExternalServices/api/asw/apps/"
    private static let pictures = "https://services.garmin.com/appsLibraryBusinessServices_v0/rest/apps/"

    /// Where the store tells about an app. Nil for an ID that is not 32 hex digits.
    public static func about(_ id: String) -> URL? {
        dashed(id).flatMap { URL(string: apps + $0) }
    }

    /// The address of the app's picture, out of what the store told about it. Nil when it has none; throws when the
    /// answer is not the store's.
    public static func picture(_ id: String, answer: Data) throws -> URL? {
        struct About: Decodable {
            var iconFileId: String?
        }
        let about = try JSONDecoder().decode(About.self, from: answer)
        guard let app = dashed(id), let file = about.iconFileId, UUID(uuidString: file) != nil else { return nil }
        return URL(string: pictures + app + "/icon/" + file)
    }

    private static func dashed(_ id: String) -> String? {
        var digits = Substring(id)
        guard digits.count == 32, digits.allSatisfy(\.isHexDigit) else { return nil }
        var parts: [Substring] = []
        for length in [8, 4, 4, 4, 12] {
            parts.append(digits.prefix(length))
            digits = digits.dropFirst(length)
        }
        return parts.joined(separator: "-")
    }
}
