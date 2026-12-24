import AppCore
import Diagnostics
import Foundation
import Observation
import WatchData
import WatchLink

/// The radio's side of the routes: the link, or a made-up watch.
protocol RoutesLink: AnyObject, Sendable {
    /// False when no watch is there.
    func sendRoute(_ file: RouteFile) async -> Bool
    func cancelRoute(id: String) async
}

/// The routes as the screens show them: what is kept on this iPhone and what is on its way to the watch.
@MainActor
@Observable
final class RoutesModel {
    /// Where the screens should go: a file was opened, or an activity saved as a route.
    enum Request: Equatable {
        case list, route(String)
    }

    /// What went into a file under way, for the journal.
    private struct Sending {
        var points = 0, bytes = 0
        var began: ContinuousClock.Instant?
    }

    /// Nil until read.
    private(set) var routes: [SavedRoute]?
    /// The share that arrived, of each route on its way.
    private(set) var progress: [String: Double] = [:]
    /// The serial of the watch met last.
    private(set) var serial: String?
    var request: Request?
    /// A short answer for the pages to show.
    var answer: String?

    @ObservationIgnored private var sending: [String: Sending] = [:]
    @ObservationIgnored private let shelf: RouteShelf
    @ObservationIgnored private let link: any RoutesLink
    /// Nil for a brand whose watches take no routes.
    @ObservationIgnored private let files: RouteFiles?
    /// Never a name or a place.
    @ObservationIgnored private let note: (String, LogLevel) -> Void

    init(shelf: RouteShelf, link: any RoutesLink, files: RouteFiles?, note: @escaping (String, LogLevel) -> Void) {
        (self.shelf, self.link, self.files, self.note) = (shelf, link, files, note)
        Task { await reload() }
    }

    func reload() async { routes = await shelf.routes }

    func meet(serial: String?) { self.serial = serial }

    /// The whole line, for the route's page.
    func line(_ id: String) async -> Route? { await shelf.route(id) }

    // MARK: Coming in

    /// A file that was opened, shared or picked.
    func open(_ url: URL) {
        Task {
            guard let (route, file) = await Self.read(url, files) else {
                request = .list
                answer = "Not a route file"
                return
            }
            await add(route, file: file)
        }
    }

    /// The way of a recorded activity.
    func save(_ activity: Activity, named name: String) async {
        let route = await Self.route(of: activity, named: name)
        guard route.points.count > 1 else { return }
        await add(route, file: nil)
    }

    private func add(_ route: Route, file: [UInt8]?) async {
        guard let saved = try? await shelf.add(route, file: file) else { return answer = "Not saved" }
        await reload()
        request = .route(saved.id)
    }

    /// The route in a file, told by what is in it, and the bytes when the watch takes them as they are.
    @concurrent
    private static func read(_ url: URL, _ files: RouteFiles?) async -> (Route, [UInt8]?)? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            // A file another app handed over is a copy of ours, and has served.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
            if isScoped { url.stopAccessingSecurityScopedResource() }
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= 30_000_000, let data = try? Data(contentsOf: url) else { return nil }
        var found: (route: Route, file: [UInt8]?)?
        if data.dropFirst(8).prefix(4).elementsEqual(".FIT".utf8) {
            let bytes = [UInt8](data)
            found = files?.read(bytes).map { ($0, bytes) }
        } else {
            found = GPX.route(data).map { ($0, nil) }
        }
        if found?.route.name.isEmpty == true { found?.route.name = url.deletingPathExtension().lastPathComponent }
        return found
    }

    @concurrent
    private static func route(of activity: Activity, named name: String) async -> Route {
        let track = activity.track
        let points = (0..<track.count).compactMap { i -> Route.Point? in
            guard let latitude = track.latitude(at: i), let longitude = track.longitude(at: i) else { return nil }
            return Route.Point(latitude: latitude, longitude: longitude, height: track.altitude(at: i))
        }
        return Route(name: name, sport: activity.sessions.first?.sport ?? .generic, points: points)
    }

    // MARK: Changing

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, routes?.first(where: { $0.id == id })?.name != name else { return }
        Task {
            // One on its way carries the old name: it starts again with the new one.
            if sending[id] != nil {
                await link.cancelRoute(id: id)
                forget(id)
            }
            await shelf.rename(id, to: name)
            await reload()
            if routes?.first(where: { $0.id == id })?.isWanted == true { await push(id) }
        }
    }

    func delete(_ id: String) {
        routes?.removeAll { $0.id == id }
        forget(id)
        Task {
            await link.cancelRoute(id: id)
            await shelf.remove(id)
            await reload()
        }
    }

    // MARK: To the watch

    /// Now, or as soon as the watch is back.
    func send(_ id: String) {
        Task {
            await shelf.want(id, true)
            await reload()
            await push(id)
        }
    }

    func stop(_ id: String) {
        forget(id)
        Task {
            await shelf.want(id, false)
            await link.cancelRoute(id: id)
            await reload()
        }
    }

    func watchIsReady() {
        Task {
            await reload()
            for route in routes ?? [] where route.isWanted { await push(route.id) }
        }
    }

    func heard(_ event: RouteEvent) {
        switch event {
        case .sending(let id, let share):
            if sending[id]?.began == nil { sending[id]?.began = .now }
            progress[id] = share
            return
        case .sent(let id):
            if let done = sending[id] { note(Self.words(done), .normal) }
        case .failed(_, let failure):
            note(Self.words(failure), .problem)
        }
        let id = switch event {
        case .sending(let id, _), .sent(let id), .failed(let id, _): id
        }
        sending[id] = nil
        Task {
            await shelf.heard(event, on: serial ?? "")
            await reload()
            // Only now, so that the button does not fall back for a moment.
            if sending[id] == nil { progress[id] = nil }
        }
    }

    private func forget(_ id: String) {
        sending[id] = nil
        progress[id] = nil
    }

    private func push(_ id: String) async {
        guard let files, sending[id] == nil else { return }
        sending[id] = Sending()
        guard let route = await shelf.route(id) else { return forget(id) }
        let made = await Self.make(route, await shelf.file(id), files)
        // Stopped or deleted while the file was made.
        guard sending[id] != nil else { return }
        sending[id] = Sending(points: made.points, bytes: made.bytes.count)
        if !(await link.sendRoute(RouteFile(id: id, bytes: made.bytes))) { forget(id) }
    }

    @concurrent
    private static func make(_ route: Route, _ original: [UInt8]?,
                             _ files: RouteFiles) async -> (bytes: [UInt8], points: Int) {
        if let original { return (original, route.points.count) }
        return files.write(route, .now)
    }

    // MARK: The journal

    private static func words(_ sent: Sending) -> String {
        let took = sent.began.map { ContinuousClock.now - $0 } ?? .zero
        let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
        let size = max(1, (sent.bytes + 500) / 1000)
        return "Route: \(sent.points) points, \(size) KB, sent in \(String(format: "%.1f", seconds)) s"
    }

    private static func words(_ failure: RouteFailure) -> String {
        func place(_ step: RouteFailure.Step) -> String {
            switch step {
            case .place: "when asked for a place"
            case .start: "at the start"
            case .piece: "at a piece"
            }
        }
        return switch failure {
        case .refused(let step, let code, let isOutright):
            "Route: refused \(place(step)) (\(isOutright ? "answer " : "")\(code))"
        case .silent(let step): "Route: no answer \(place(step))"
        case .interrupted: "Route: cut off"
        }
    }
}
