import AppCore
import Diagnostics
import Foundation
import Observation
import Outland
import Trails
import WatchLink

/// A route somebody draws by touching the map. A touch is on the map at once, and the way to it follows along trails and
/// roads; several quick ones wait in line. It stays until it is cleared, also while the page is closed.
@MainActor
@Observable
final class RouteDrawing {
    /// What the page shows of it.
    enum Reply: Equatable {
        case noOtherWay, failed(AroundFailure)
    }

    /// What was drawn, worked out once for every change.
    private(set) var line: [MapPlace] = []
    private(set) var places: [MapPlace] = []
    private(set) var straight: [[MapPlace]] = []
    private(set) var metres = 0.0
    /// Metres of it that are private or closed, says the map.
    private(set) var closed = 0.0
    private(set) var isClosed = false
    private(set) var isThereAndBack = false
    /// Touched, with no way there yet.
    private(set) var ahead: [MapPlace] = []
    /// Its heights, or those of what it was until a moment ago.
    private(set) var shape: RouteShape?
    /// What it is called as long as nobody gives it a name: after the trails it follows.
    private(set) var trailName: String?
    /// The name somebody gave it.
    var name: String?
    /// Metres from the start to the finger on the heights.
    var held: Double?
    var reply: Reply?
    /// Another one: all of it should be in sight.
    private(set) var view: UUID?
    /// Tells this drawing from others among the saved routes.
    private(set) var key = RouteDrawing.newKey()
    /// It is on the shelf the way it is now.
    private(set) var isKept = false

    private enum Goal {
        case place(MapPlace, reach: Double), start
    }

    private struct Touch {
        let id = UUID()
        var goal: Goal
    }

    @ObservationIgnored private var way = DrawnWay()
    /// Its line with heights, once that is there.
    @ObservationIgnored private var measured: Route?
    @ObservationIgnored private let source: any WaySource
    /// Those found around it, for its name.
    @ObservationIgnored var trails: () -> [Trail] = { [] }
    @ObservationIgnored private var touches: [Touch] = []
    @ObservationIgnored private var walking: Task<Void, Never>?
    @ObservationIgnored private var measuring: Task<Void, Never>?
    @ObservationIgnored private var keeping: Task<String?, Never>?
    @ObservationIgnored private let note: (String, LogLevel) -> Void

    /// Metres: a trail farther than this from a touch was not meant by it, however small the map is.
    private static let farthest = 60.0

    init(source: any WaySource, note: @escaping (String, LogLevel) -> Void) { (self.source, self.note) = (source, note) }

    var isEmpty: Bool { places.isEmpty && ahead.isEmpty }
    var isBusy: Bool { !ahead.isEmpty }
    var hasWay: Bool { line.count > 1 }

    /// The page opens. What is on the shelf already makes room for the next one.
    func open(beside shelf: ShelfModel<SavedRoute>) { if isKept, shelf.saved(as: key) != nil { clear() } }

    /// Puts it on the shelf, in place of what it was before it was changed. Nil when that failed.
    func keep(on shelf: ShelfModel<SavedRoute>, named name: String) async -> String? {
        // Asked for twice while the heights are on their way it is still one route.
        if let keeping { return await keeping.value }
        let task = Task { await put(on: shelf, named: name) }
        keeping = task
        defer { keeping = nil }
        return await task.value
    }

    private func put(on shelf: ShelfModel<SavedRoute>, named name: String) async -> String? {
        let (key, line) = (key, line)
        if isKept, let old = shelf.saved(as: key) { return old.id }
        // Cleared meanwhile: nobody wants it any more.
        guard let route = await route(named: name), key == self.key else { return nil }
        if let old = shelf.saved(as: key) { shelf.delete(old.id) }
        let id = await shelf.keep(route, as: key)
        isKept = id != nil && key == self.key && line == self.line
        return id
    }

    /// The whole line with its heights, for the shelf and other apps.
    func route(named name: String) async -> Route? {
        guard hasWay else { return nil }
        var route = if let measured { measured } else { await Self.route(along: line, from: source) }
        route.name = name
        return route
    }

    // MARK: Touching

    /// `reach`: metres that a finger is wide there.
    func touch(_ place: MapPlace, reach: Double) {
        // On the first dot: back to it.
        if let start = places.first, hasWay, !isClosed, [start].distance(from: place) <= reach { return close() }
        go(.place(place, reach: min(reach, Self.farthest)))
        ahead.append(place)
    }

    /// Back to where it began, another way if there is one.
    func close() {
        guard !isClosed, hasWay || ahead.count > 1, let start = places.first ?? ahead.first else { return }
        go(.start)
        ahead.append(start)
    }

    /// Back to where it began, the same way.
    func turnBack() {
        guard hasWay, !isClosed, !isBusy else { return }
        way.turnBack()
        changed(seesAll: true)
    }

    func reverse() {
        guard hasWay, !isBusy else { return }
        way.reverse()
        changed()
    }

    /// Takes the last touch back, also one that still waits.
    func undo() {
        if touches.isEmpty {
            way.undo()
            return changed()
        }
        touches.removeLast()
        ahead.removeLast()
        if touches.isEmpty { stop() }
    }

    func clear() {
        stop()
        way = DrawnWay()
        (key, name, view) = (Self.newKey(), nil, nil)
        changed()
    }

    private static func newKey() -> String { "drawn|\(UUID().uuidString)" }

    // MARK: Finding the way

    private func go(_ goal: Goal) {
        touches.append(Touch(goal: goal))
        reply = nil
        guard walking == nil else { return }
        walking = Task {
            while let next = touches.first {
                do {
                    let isLast = try await walk(next)
                    guard !Task.isCancelled else { return }
                    // Taken back meanwhile.
                    guard touches.first?.id == next.id else { continue }
                    touches.removeFirst()
                    ahead.removeFirst()
                    changed(seesAll: isLast)
                } catch {
                    guard !Task.isCancelled else { return }
                    let failure = AroundFailure(error)
                    reply = .failed(failure)
                    note("Drawing: \(failure.reason)", .problem)
                    return stop()
                }
            }
            walking = nil
        }
    }

    /// True when the way is closed with it.
    private func walk(_ touch: Touch) async throws -> Bool {
        switch touch.goal {
        case .place(let place, let reach):
            let place = try await source.nearestWay(to: place, within: reach) ?? place
            guard let end = way.end else {
                if isWanted(touch) { way.begin(at: place) }
                return false
            }
            // The same place twice is no way.
            guard place != end else { return false }
            let leg = try await source.way(from: end, to: place, avoiding: [])
            if isWanted(touch) { way.add(leg, to: place) }
            return false
        case .start:
            guard let start = way.start, let end = way.end, start != end else { return false }
            let leg = try await source.way(from: end, to: start, avoiding: way.legs.map(\.line))
            guard isWanted(touch) else { return false }
            way.add(leg, to: start)
            if leg.repeated > leg.metres / 2 { reply = .noOtherWay }
            return true
        }
    }

    private func isWanted(_ touch: Touch) -> Bool { !Task.isCancelled && touches.first?.id == touch.id }

    private func stop() {
        walking?.cancel()
        walking = nil
        (touches, ahead) = ([], [])
    }

    // MARK: What it takes

    private func changed(seesAll: Bool = false) {
        (line, straight, metres, closed) = (way.line, way.straight, way.metres, way.closed)
        (isClosed, isThereAndBack) = (way.isClosed, way.isThereAndBack)
        // The first one again needs no second dot.
        places = isClosed ? way.places.dropLast() : way.places
        (held, measured, isKept) = (nil, nil, false)
        if seesAll { view = UUID() }
        measuring?.cancel()
        guard hasWay else { return (shape, trailName) = (nil, nil) }
        measuring = Task { [line, source, trails = trails()] in
            let name = await Self.name(along: line, among: trails)
            guard !Task.isCancelled else { return }
            trailName = name
            let route = await Self.route(along: line, from: source), shape = await Self.shape(of: route)
            if !Task.isCancelled { (measured, self.shape) = (route, shape) }
        }
    }

    /// The trails around it are known now, and it was drawn before that: it may get its name from them after all.
    func nameAgain() {
        guard hasWay, trailName == nil, !isKept else { return }
        Task { [line, trails = trails()] in
            let name = await Self.name(along: line, among: trails)
            if line == self.line, trailName == nil, !isKept { trailName = name }
        }
    }

    /// Without its heights when they cannot be had: a line is worth something without them.
    private static func route(along line: [MapPlace], from source: any WaySource) async -> Route {
        if let route = try? await source.route(along: line, name: "") { return route }
        return Route(name: "", sport: .hiking, points: line.map { Route.Point(latitude: $0.latitude, longitude: $0.longitude) })
    }

    @concurrent
    private static func shape(of route: Route) async -> RouteShape { RouteShape(route) }

    @concurrent
    private static func name(along line: [MapPlace], among trails: [Trail]) async -> String? { trails.name(along: line) }
}
