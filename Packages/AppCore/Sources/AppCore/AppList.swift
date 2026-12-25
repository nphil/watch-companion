import AppSources
import Foundation
import WatchLink

/// What an app's one button is.
public enum AppButton: Equatable, Sendable {
    case get, update
    /// The share that is done, 0 to 1.
    case moving(Double)
    case waiting
    case installed
    case failed(AppFailure)
}

/// An app as the pages show it: on the watch, on offer in a source, or both.
public struct ListedApp: Equatable, Sendable, Identifiable {
    public var id: String
    /// Nil while it is not on the watch.
    public var onWatch: WatchApp?
    /// Nil for one no source knows.
    public var offer: OfferedApp?
    /// The source `offer` is from.
    public var source: URL?
    /// Nil where nothing can be done: no file for this watch, or a watch that was never met.
    public var button: AppButton?
    /// A newer version than the one on the watch is on offer.
    public var hasUpdate: Bool
    /// The newest version for this watch.
    public var newest: OfferedApp.Version?
    /// What it takes on the watch, or would.
    public var bytes: Int?

    public var name: String { offer?.name ?? onWatch?.name ?? "" }
    public var kind: WatchApp.Kind { offer?.kind ?? onWatch?.kind ?? .app }
}

/// The watch's apps and the sources' offers, put together.
public struct AppList: Equatable, Sendable {
    private var watch: WatchApps?
    private var sources: [AppSource] = []
    private var progress: [String: AppProgress] = [:]
    private var product: Int?

    /// The apps on the watch that did not come with it, by name.
    public private(set) var installed: [ListedApp] = []
    /// Those of `installed` with a newer version on offer.
    public var updates: [ListedApp] { installed.filter(\.hasUpdate) }

    public init() {}

    public init(watch: WatchApps?, sources: [AppSource], progress: [String: AppProgress], product: Int?) {
        (self.watch, self.sources, self.progress, self.product) = (watch, sources, progress, product)
        // The watch can list one app twice, each time with its whole size.
        var seen: Set<String> = []
        installed = (watch?.apps ?? []).filter { !$0.isBuiltIn && seen.insert($0.id).inserted }.compactMap { app($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The apps of one source, in its order.
    public func apps(in source: URL) -> [ListedApp] {
        guard let found = sources.first(where: { $0.address == source }) else { return [] }
        return found.apps.compactMap { app($0.id, from: source) }
    }

    /// One app, as `source` offers it where it does.
    public func app(_ id: String, from source: URL? = nil) -> ListedApp? {
        let onWatch = watch?.apps.first { $0.id == id }
        let offers = sources.flatMap { source in source.apps.filter { $0.id == id }.map { (source.address, $0) } }
        // The one asked for, else the one the app on the watch came from, else one with a file for this watch.
        let chosen = offers.first { $0.0 == source }
            ?? offers.first { offer in onWatch.flatMap { offer.1.version(of: $0, on: product) } != nil }
            ?? offers.first { $0.1.newest(for: product) != nil }
            ?? offers.first
        guard chosen != nil || onWatch != nil else { return nil }
        let newest = chosen?.1.newest(for: product)
        var hasUpdate = false
        if let onWatch, !onWatch.isBuiltIn, let chosen, let newest {
            hasUpdate = chosen.1.version(of: onWatch, on: product)?.name != newest.version.name
        }
        let button: AppButton? = switch progress[id] {
        case .moving(let share): .moving(share)
        case .waitingForWatch: .waiting
        case .failed(let failure) where failure != .watch(.cancelled): .failed(failure)
        default:
            if onWatch != nil { hasUpdate ? .update : .installed } else { newest != nil ? .get : nil }
        }
        return ListedApp(id: id, onWatch: onWatch, offer: chosen?.1, source: chosen?.0, button: button,
                         hasUpdate: hasUpdate, newest: newest?.version, bytes: onWatch?.bytes ?? newest?.file.bytes)
    }
}
