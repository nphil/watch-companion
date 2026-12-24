import AppSources
import Foundation
import WatchLink

/// A route meant for the watch, as screens show it.
public struct ShelfRoute: Equatable, Sendable, Identifiable {
    /// What the app calls it, any text.
    public var id: String
    public var name: String
    /// When it was put here, last time.
    public var added: Date
    /// `.waiting`, `.sending(share)` or `.onWatch`: every route is meant for the watch.
    public var state: ShelfMap.State
}

/// What the shelf knows of its routes. Each is kept in two files: the `Route` as it came, so that its turns can be found
/// again in other maps, and the pieces the watch gets.
struct RouteShelf: Sendable {
    /// What is remembered between launches, newest first.
    struct Entry: Codable {
        /// The app's name for it, and the watch's.
        var id: String, key: String
        var name: String
        var added: Date
        /// Made from the pieces, and how many they are.
        var content: String
        var count: Int
        /// What the kept `Route` hashes to.
        var file: String
        /// The box around the line, in z16 units.
        var low: Point, high: Point
        var hasOwnTurns: Bool
        /// Set when a map there changed: the turns are to be found again.
        var stale: Int?
    }

    /// The pieces of each, by the app's name for it.
    var pieces: [String: [Data]] = [:]
    /// The furthest piece asked for since the last plan, by content.
    var reached: [String: Int] = [:]
    /// Which addition or removal of a route was the last, so that one that takes longer does not undo it.
    var tickets: [String: Int] = [:]
    /// Goes up with every change of the maps.
    var mapsChanged = 0
    var counter = 0
    /// Finds turns again, one route at a time.
    var work: Task<Void, Never>?

    mutating func next() -> Int {
        counter += 1
        return counter
    }
}

extension MapShelf {
    /// Newest first.
    public var routes: [ShelfRoute] {
        state.withLock { state in
            let have = state.memory.watch.routes ?? [:]
            return (state.memory.routes ?? []).map { entry in
                let stored = have[entry.content] ?? 0, asked = state.routes.reached[entry.content]
                let here = max(stored, asked ?? 0)
                let progress: ShelfMap.State = stored >= entry.count ? .onWatch
                    : here > 0 || asked != nil ? .sending(Double(here) / Double(entry.count)) : .waiting
                return ShelfRoute(id: entry.id, name: entry.name, added: entry.added, state: progress)
            }
        }
    }

    /// Nil while the watch has never asked for a plan; else whether Outland there takes routes (build 11 or newer).
    public var takesRoutes: Bool? {
        state.withLock { state in
            let watch = state.memory.watch
            return watch.app == nil && watch.hasAsked != true ? nil : watch.app ?? 0 >= 11
        }
    }

    /// Puts a route on the shelf, in the place of the one with the same id; the watch gets it when it next asks. A route of
    /// fewer than two different points is ignored.
    @concurrent public func addRoute(_ route: Route, id: String) async {
        let (ticket, files, maps) = state.withLock { state in
            let ticket = state.routes.next()
            state.routes.tickets[id] = ticket
            return (ticket, state.files, state.routes.mapsChanged)
        }
        guard let made = RoutePieces(route, tile: { Self.newest($0, files) }),
              let kept = try? Self.routeEncoder().encode(route) else { return }
        let key = RoutePieces.hex(SHA256Sum.of(Data(id.utf8)))
        let entry = RouteShelf.Entry(id: id, key: key, name: route.name, added: Date(), content: made.id,
                                     count: made.pieces.count, file: RoutePieces.hex(SHA256Sum.of(kept)), low: made.low,
                                     high: made.high, hasOwnTurns: RoutePieces.hasTurns(route))
        let line = Self.temporary(), pieces = Self.temporary()
        defer { for url in [line, pieces] { try? FileManager.default.removeItem(at: url) } }
        guard (try? kept.write(to: line)) != nil, (try? Self.packed(made.pieces).write(to: pieces)) != nil else { return }
        change { state in
            guard state.routes.tickets[id] == ticket,
                  (try? Self.move(line, to: Self.routeURL(key, folder))) != nil,
                  (try? Self.move(pieces, to: Self.piecesURL(key, folder))) != nil else { return }
            var entry = entry
            // The maps changed while this was made.
            if state.routes.mapsChanged != maps, !entry.hasOwnTurns { entry.stale = state.routes.next() }
            var entries = state.memory.routes ?? []
            let before = entries.first { $0.id == id }
            entries.removeAll { $0.id == id }
            entries.insert(entry, at: 0)
            state.memory.routes = entries
            state.memory.leavingRoutes?.remove(entry.content)
            if let before { Self.retire(before.content, &state) }
            state.routes.pieces[id] = made.pieces
        }
        beginRouteWork()
    }

    /// Takes a route off the shelf, and off the watch when it next asks.
    public func removeRoute(_ id: String) {
        change { state in
            state.routes.tickets[id] = state.routes.next()
            guard let entry = state.memory.routes?.first(where: { $0.id == id }) else { return }
            state.memory.routes?.removeAll { $0.id == id }
            state.routes.pieces[id] = nil
            Self.retire(entry.content, &state)
            for file in [Self.routeURL(entry.key, folder), Self.piecesURL(entry.key, folder)] {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: When the watch asks

    /// What the plan says about routes; `have`: finished pieces per route.
    func planRoutes(have: [String: Int], _ state: inout State) -> Message.Routes {
        state.memory.leavingRoutes?.formIntersection(have.keys)
        var seen: Set<String> = []
        let planned = (state.memory.routes ?? []).filter {
            state.routes.pieces[$0.id] != nil && seen.insert($0.content).inserted
        }
        return Message.Routes(remove: (state.memory.leavingRoutes ?? []).sorted(),
                              planned: planned.map { ($0.key, $0.content, $0.count) })
    }

    func routeAnswer(_ content: String, from number: Int, size: Int) -> [UInt8]? {
        let (pieces, isNews) = state.withLock { state -> ([Data]?, Bool) in
            guard let entry = state.memory.routes?.first(where: { $0.content == content }),
                  let pieces = state.routes.pieces[entry.id], pieces.indices.contains(number) else { return (nil, false) }
            // Asked for this one, so all before it arrived.
            let isNews = number > state.routes.reached[content] ?? -1
            if isNews { state.routes.reached[content] = number }
            return (pieces, isNews)
        }
        if isNews { tell(.changed) }
        return pieces.map { Message.route($0, from: number, size: size) }
    }

    /// Whether the watch has something to load or delete.
    static func areRoutesWaiting(_ routes: [ShelfRoute], _ state: State) -> Bool {
        routes.contains { $0.state != .onWatch }
            || (state.memory.leavingRoutes ?? []).contains {
                state.memory.watch.routes?[$0] != nil || state.routes.reached[$0] != nil
            }
    }

    // MARK: When the maps change

    /// Notes which routes run through these maps: their turns are to be found again.
    static func mapsChanged(_ maps: [MapFile], _ state: inout State) {
        state.routes.mapsChanged += 1
        let boxes = maps.compactMap { map -> (low: Point, high: Point)? in
            guard let closest = map.rectangles.last else { return nil }
            let side = Double(MapFile.units << (MapFile.closestZoom - closest.z))
            return (Point(Double(closest.x), Double(closest.y)) * side,
                    Point(Double(closest.x + closest.width), Double(closest.y + closest.height)) * side)
        }
        for index in (state.memory.routes ?? []).indices {
            guard let entry = state.memory.routes?[index], !entry.hasOwnTurns,
                  boxes.contains(where: { all($0.low .<= entry.high) && all($0.high .>= entry.low) }) else { continue }
            state.memory.routes?[index].stale = state.routes.next()
        }
    }

    /// Starts finding turns again where that is due.
    func beginRouteWork() {
        state.withLock { state in
            guard state.routes.work == nil, state.memory.routes?.contains(where: { $0.stale != nil }) == true else { return }
            state.routes.work = Task.detached { self.reworkRoutes() }
        }
    }

    /// Returns once no route waits for its turns.
    func routesSettled() async {
        while let work = state.withLock({ $0.routes.work }) { await work.value }
    }

    private func reworkRoutes() {
        while let (entry, files, ticket) = state.withLock({ state -> (RouteShelf.Entry, [String: MapFile], Int?)? in
            guard let entry = state.memory.routes?.first(where: { $0.stale != nil }) else {
                state.routes.work = nil
                return nil
            }
            return (entry, state.files, state.routes.tickets[entry.id])
        }) {
            let made = Self.route(entry, in: folder).flatMap { route in
                RoutePieces(route, tile: { Self.newest($0, files) })
            }
            let pieces = Self.temporary()
            defer { try? FileManager.default.removeItem(at: pieces) }
            let isWritten = made.map { (try? Self.packed($0.pieces).write(to: pieces)) != nil } ?? false
            change { state in
                guard state.routes.tickets[entry.id] == ticket,
                      let index = state.memory.routes?.firstIndex(where: { $0.id == entry.id }),
                      let now = state.memory.routes?[index] else { return }
                // Changed again meanwhile: once more.
                if now.stale == entry.stale { state.memory.routes?[index].stale = nil }
                guard let made, isWritten,
                      (try? Self.move(pieces, to: Self.piecesURL(entry.key, folder))) != nil else { return }
                state.memory.routes?[index].content = made.id
                state.memory.routes?[index].count = made.pieces.count
                state.routes.pieces[entry.id] = made.pieces
                state.memory.leavingRoutes?.remove(made.id)
                if made.id != now.content { Self.retire(now.content, &state) }
            }
        }
    }

    // MARK: Files

    /// Reads the pieces of the routes remembered. One whose `Route` is gone or damaged is left out; pieces that are gone or
    /// damaged are made again.
    static func loadRoutes(_ state: inout State, in folder: URL) {
        var entries: [RouteShelf.Entry] = []
        for var entry in state.memory.routes ?? [] {
            guard let kept = try? Data(contentsOf: routeURL(entry.key, folder), options: .alwaysMapped),
                  RoutePieces.hex(SHA256Sum.of(kept)) == entry.file else { continue }
            if let data = try? Data(contentsOf: piecesURL(entry.key, folder)), let pieces = unpacked(data),
               pieces.count == entry.count, RoutePieces.id(of: pieces) == entry.content {
                state.routes.pieces[entry.id] = pieces
            } else {
                entry.stale = state.routes.next()
            }
            entries.append(entry)
        }
        if state.memory.routes != nil { state.memory.routes = entries }
    }

    /// The watch is to remove this content, unless another route still has it.
    private static func retire(_ content: String, _ state: inout State) {
        guard state.memory.routes?.contains(where: { $0.content == content }) != true else { return }
        state.memory.leavingRoutes = (state.memory.leavingRoutes ?? []).union([content])
    }

    private static func route(_ entry: RouteShelf.Entry, in folder: URL) -> Route? {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf",
                                                                        nan: "nan")
        guard let data = try? Data(contentsOf: routeURL(entry.key, folder)) else { return nil }
        return try? decoder.decode(Route.self, from: data)
    }

    private static func routeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf",
                                                                      nan: "nan")
        return encoder
    }

    /// Each piece behind its length.
    private static func packed(_ pieces: [Data]) -> Data {
        var out = Data()
        for piece in pieces {
            out.append(UInt8(piece.count >> 8))
            out.append(UInt8(piece.count & 255))
            out += piece
        }
        return out
    }

    private static func unpacked(_ data: Data) -> [Data]? {
        var pieces: [Data] = [], rest = data[...]
        while !rest.isEmpty {
            guard rest.count >= 2 else { return nil }
            let length = Int(rest[rest.startIndex]) << 8 | Int(rest[rest.startIndex + 1])
            rest = rest.dropFirst(2)
            guard rest.count >= length else { return nil }
            pieces.append(Data(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        return pieces
    }

    private static func move(_ file: URL, to place: URL) throws {
        if FileManager.default.fileExists(atPath: place.path) { try FileManager.default.removeItem(at: place) }
        try FileManager.default.moveItem(at: file, to: place)
    }

    static func routeURL(_ key: String, _ folder: URL) -> URL { folder.appending(path: "\(key).route") }
    static func piecesURL(_ key: String, _ folder: URL) -> URL { folder.appending(path: "\(key).pieces") }
}
