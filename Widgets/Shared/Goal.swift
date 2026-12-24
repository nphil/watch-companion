import Foundation

/// The page a widget opens in the app.
enum Goal: String {
    case today, sleep, battery, apps, routes, workouts

    var url: URL? { URL(string: "\(Self.scheme)://\(rawValue)") }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme, let goal = url.host().flatMap(Goal.init(rawValue:)) else { return nil }
        self = goal
    }

    private static let scheme = Bundle.main.object(forInfoDictionaryKey: "AppScheme") as? String ?? ""
}
