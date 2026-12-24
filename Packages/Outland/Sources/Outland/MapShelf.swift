import AppSources
import Foundation
import Synchronization
import WatchLink

/// A map on the phone, as screens show it.
public struct ShelfMap: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable {
        /// Not on the watch, by choice or for want of room. The phone hands it single pieces when it needs them.
        case onPhone
        /// Comes to the watch as soon as Outland runs there.
        case waiting
        /// The share that arrived, 0 to 1. It never falls.
        case sending(Double)
        case onWatch
    }

    public var info: MapInfo
    /// The choice, see `MapShelf.setForWatch`.
    public var isForWatch: Bool
    public var state: State
    /// False when the closest zoom levels did not fit on the watch and come from the phone when they are needed.
    public var isWhole: Bool

    public var id: String { info.id }
}

public enum ShelfEvent: Equatable, Sendable {
    /// `maps` says something else now.
    case changed
    /// Something the watch measured, for the journal. Never holds a position.
    case note(String)
}

/// The maps on the phone, and the phone's answers to Outland on the watch (`watch/outland/PHONE.md` of the notes
/// repository). One instance per app.
///
/// `answer` returns within milliseconds and needs no network, so it can run on the link's own queue while iOS has the
/// app awake only for a moment. Only a map that the watch asks for is made on the side, and the watch goes on asking how
/// far it is, which keeps the app awake.
public final class MapShelf: Sendable {
    /// No server can have this name, so a request never leaves the phone, whichever app holds the watch.
    public static let host = "outland.invalid"

    static let sizes = 1000...30_000

    /// What the shelf remembers between launches.
    private struct Memory: Codable {
        struct Entry: Codable { var id: String, isForWatch: Bool }
        var maps: [Entry] = []
        /// Not wanted on the watch any more, but perhaps still there.
        var leaving: Set<String> = []
        var watch = Watch()
        /// Optional like everything new here: without it in the file the maps must still be found.
        var trial: PackingTrial?
    }

    /// What the watch last said it has.
    struct Watch: Codable, Equatable {
        /// Finished blocks per map.
        var blocks: [String: Int] = [:]
        var bytes = 0
        var blockSize = 6000
        /// Outland's build number.
        var app: Int?
    }

    private struct State {
        var memory = Memory()
        var files: [String: MapFile] = [:]
        var blocks: [String: (size: Int, blocks: Blocks)] = [:]
        /// The furthest block asked for since the last plan.
        var reached: [String: Int] = [:]
        var listeners: [UUID: AsyncStream<ShelfEvent>.Continuation] = [:]
        /// When an answer was packed to see whether the watch can read it.
        var triedAt: Date?
        var hasToldWish = false
        var making: Making?
        /// What the watch has not heard yet.
        var failure: (area: Rectangle, error: AreaError)?
    }

    /// One at a time: whoever asks for another place wants that one instead.
    private struct Making {
        var area: Rectangle
        var task: Task<MapInfo, any Error>
        var listeners: [@Sendable (Double) -> Void]
        var share = 0.0
    }

    private let folder: URL
    private let web: any Web
    /// What the maps may take on the watch.
    private let room: Int
    private let triesPacking: Bool
    private let state: Mutex<State>

    /// Opens the shelf. A map whose file is gone or damaged is left out.
    ///
    /// The watch gives an app 10 MB: 9 for maps, the rest for pieces fetched on the way. `web` is where maps are made from.
    /// `triesPacking` lets it find out on the real watch whether that reads packed answers (`PackingTrial`): only when its
    /// owner has said yes.
    public init(folder: URL, room: Int = 9_000_000, web: (any Web)? = nil, triesPacking: Bool = false) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var state = State()
        if let saved = try? Data(contentsOf: Self.memory(in: folder)),
           let memory = try? JSONDecoder().decode(Memory.self, from: saved) { state.memory = memory }
        for entry in state.memory.maps { state.files[entry.id] = try? MapFile(Self.file(entry.id, in: folder)) }
        state.memory.maps.removeAll { state.files[$0.id] == nil }
        (self.folder, self.room, self.web, self.triesPacking) = (folder, room, web ?? OpenSources.web, triesPacking)
        self.state = Mutex(state)
    }

    // MARK: What the screens ask for

    /// In the order they were added.
    public var maps: [ShelfMap] {
        state.withLock { state in
            let levels = levels(&state)
            return state.memory.maps.compactMap { entry in
                guard let file = state.files[entry.id] else { return nil }
                guard let level = levels[entry.id], level > 0 else {
                    return ShelfMap(info: file.info, isForWatch: entry.isForWatch, state: .onPhone, isWhole: false)
                }
                let wanted = Self.blocks(of: file, &state).through[level - 1]
                let have = state.memory.watch.blocks[entry.id] ?? 0
                let here = max(have, state.reached[entry.id] ?? 0)
                let progress: ShelfMap.State = have >= wanted ? .onWatch
                    : here > 0 || state.reached[entry.id] != nil ? .sending(Double(here) / Double(wanted)) : .waiting
                return ShelfMap(info: file.info, isForWatch: true, state: progress,
                                isWhole: level == file.rectangles.count)
            }
        }
    }

    /// Something waits for the watch to ask: a map to load or to delete. A good moment to open Outland there.
    public var isWaitingForWatch: Bool {
        maps.contains { $0.state != .onWatch && $0.state != .onPhone } || state.withLock { state in
            state.memory.leaving.contains { state.memory.watch.blocks[$0] != nil }
        }
    }

    /// Takes in a downloaded file by moving it. It is meant for the watch from then on. A new version of a map takes the
    /// place of the one before, here and on the watch.
    @discardableResult
    public func add(_ url: URL) throws(MapError) -> MapInfo { try add(url, isFirst: false) }

    private func add(_ url: URL, isFirst: Bool) throws(MapError) -> MapInfo {
        let map = try MapFile(url)
        guard map.isSound else { throw .damaged }
        let id = map.info.id, place = Self.file(id, in: folder)
        do {
            if FileManager.default.fileExists(atPath: place.path) { try FileManager.default.removeItem(at: place) }
            try FileManager.default.moveItem(at: url, to: place)
        } catch {
            throw .notKept
        }
        let kept = try MapFile(place)
        var older: String?
        change { state in
            state.memory.leaving.remove(id)
            if !state.memory.maps.contains(where: { $0.id == id }) {
                if let index = state.memory.maps.firstIndex(where: { state.files[$0.id]?.info.isSameArea(as: kept.info) == true }) {
                    let before = state.memory.maps[index].id
                    state.memory.maps[index].id = id
                    Self.forget(before, &state)
                    older = before
                } else {
                    state.memory.maps.append(.init(id: id, isForWatch: true))
                }
            }
            if isFirst { Self.bring(id, &state) }
            state.files[id] = kept
        }
        if let older { try? FileManager.default.removeItem(at: Self.file(older, in: folder)) }
        return kept.info
    }

    /// Deletes a map here, and on the watch when it next asks.
    public func remove(_ id: String) {
        change { state in
            state.memory.maps.removeAll { $0.id == id }
            Self.forget(id, &state)
        }
        try? FileManager.default.removeItem(at: Self.file(id, in: folder))
    }

    /// Whether the map belongs on the watch. Without it the phone still hands over what the watch needs on the way.
    public func setForWatch(_ id: String, _ isForWatch: Bool) {
        change { state in
            guard let index = state.memory.maps.firstIndex(where: { $0.id == id }) else { return }
            state.memory.maps[index].isForWatch = isForWatch
            state.reached[id] = nil
            if isForWatch { state.memory.leaving.remove(id) } else { state.memory.leaving.insert(id) }
        }
    }

    /// Makes a map of the land around a place, about ten miles by ten, out of open data from the web, and takes it in. It
    /// goes to the watch before all others. `progress` gets a share that never falls. Cancel the task to stop. Throws an
    /// `AreaError`.
    ///
    /// The map is named after the place it is of: a journal must hold neither its name nor what is asked from the web.
    @discardableResult
    public func make(around place: MapPlace, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> MapInfo {
        let task = begin(around: place.point, progress)
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// How far the map is that is being made, 0 to 1, whether the phone or the watch asked for it. Nil when there is none.
    public var making: Double? { state.withLock { $0.making?.share } }

    public func events() -> AsyncStream<ShelfEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ShelfEvent.self)
        let id = UUID()
        continuation.onTermination = { [weak self] _ in self?.state.withLock { $0.listeners[id] = nil } }
        state.withLock { $0.listeners[id] = continuation }
        return stream
    }

    // MARK: What the watch asks for

    public func answer(_ request: WebRequest) -> WebAnswer {
        guard request.host == Self.host, request.method == .get, request.format == .text,
              let address = URLComponents(string: request.address) else { return .status(400) }
        let path = address.path.split(separator: "/")
        guard path.count == 2, path[0] == "1" else { return .status(404) }
        let values = Dictionary((address.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        let size = values["size"].flatMap { Int($0) }.map { min(max($0, Self.sizes.lowerBound), Self.sizes.upperBound) }
        let bytes: [UInt8]?
        switch path[1] {
        case "plan":
            guard let size, let have = values["have"].flatMap(Self.progress) else { return .status(400) }
            bytes = plan(have: have, bytes: values["used"].flatMap { Int($0) } ?? 0, size: size,
                         app: values["app"].flatMap { Int($0) })
        case "block":
            guard let size, let map = values["map"], let number = values["n"].flatMap({ Int($0) }) else { return .status(400) }
            bytes = block(number, of: map, size: size)
        case "tiles":
            guard let size, let tiles = values["t"].flatMap(Self.tiles) else { return .status(400) }
            bytes = pieces(tiles, size: size)
        case "area":
            guard let x = values["x"].flatMap({ Int($0) }), let y = values["y"].flatMap({ Int($0) }),
                  (0..<Int(MapPlace.around)).contains(x), (0..<Int(MapPlace.around)).contains(y) else { return .status(400) }
            bytes = Message.area(area(around: Point(Double(x), Double(y))))
        case "route":
            bytes = state.withLock { $0.files[values["map"] ?? ""].flatMap { Message.route($0.route) } }
        case "note":
            guard let text = values["text"], text.count <= 200, text.allSatisfy(Self.isPlain) else { return .status(400) }
            tell(.note(text))
            return done(with: text, request)
        default:
            bytes = nil
        }
        return bytes.map { .text(Data($0).base64EncodedString()) } ?? .status(404)
    }

    /// The answer to a note. Now and then it is packed, to find out whether the watch can read that.
    private func done(with note: String, _ request: WebRequest) -> WebAnswer {
        let plain = WebAnswer.text(Data(Message.done).base64EncodedString())
        guard triesPacking else { return plain }
        var news: [String] = [], way: Packing?
        change { state in
            if !state.hasToldWish {
                state.hasToldWish = true
                news.append("The watch \(request.takesPacked ? "asks for" : "does not ask for") packed answers")
            }
            var trial = state.memory.trial ?? PackingTrial()
            if let word = trial.hear(note) { news.append(word) }
            // Outland says since build 5 what became of it.
            if request.takesPacked, state.memory.watch.app ?? 0 >= 5, state.triedAt.map({ $0.timeIntervalSinceNow < -600 }) ?? true {
                if trial.isOpen { news.append("No word from the watch about the packed answer: not tried again") }
                way = trial.begin()
                if way != nil { state.triedAt = Date() }
            }
            state.memory.trial = trial
        }
        news.forEach { tell(.note($0)) }
        guard let way else { return plain }
        return .packed(Data(Message.done + [PackingTrial.number(of: way)]).base64EncodedString(), way)
    }

    private func plan(have blocks: [String: Int], bytes: Int, size: Int, app: Int?) -> [UInt8] {
        var answer: [UInt8] = []
        change { state in
            state.memory.watch = Watch(blocks: blocks, bytes: bytes, blockSize: size, app: app)
            state.reached = [:]
            state.memory.leaving.formIntersection(blocks.keys)
            let levels = levels(&state)
            let maps = state.memory.maps.compactMap { entry -> Message.Planned? in
                guard let level = levels[entry.id], level > 0, let file = state.files[entry.id] else { return nil }
                let through = Self.blocks(of: file, &state).through
                return Message.Planned(file: file, levels: (0..<level).map { (file.rectangles[$0], through[$0]) },
                                       bytes: (0..<level).reduce(0) { $0 + file.size(ofLevel: $1) })
            }
            answer = Message.plan(remove: state.memory.leaving.sorted(), maps: maps)
        }
        return answer
    }

    private func block(_ number: Int, of id: String, size: Int) -> [UInt8]? {
        let (tiles, isNews) = state.withLock { state -> ([(Tile, Data)]?, Bool) in
            guard let file = state.files[id] else { return (nil, false) }
            if state.memory.watch.blockSize != size { state.memory.watch.blockSize = size }
            guard let block = Self.blocks(of: file, &state)[number] else { return (nil, false) }
            // Asked for this one, so all before it arrived.
            let isNews = number > state.reached[id] ?? -1
            if isNews { state.reached[id] = number }
            return (block.map { ($0, file.content(of: $0) ?? Data()) }, isNews)
        }
        if isNews { tell(.changed) }
        return tiles.map(Message.tiles)
    }

    private func pieces(_ wanted: [Tile], size: Int) -> [UInt8] {
        state.withLock { state in
            var room = size - Blocks.header, found: [(Tile, Data)] = []
            for tile in wanted {
                let content = Self.newest(tile, state.files) ?? Data()
                room -= content.count + Blocks.tileHeader
                if room < 0, !found.isEmpty { break }
                found.append((tile, content))
            }
            return Message.tiles(found)
        }
    }

    // MARK: Making a map

    /// The watch is off the map there and wants one.
    private func area(around place: Point) -> Message.Making {
        let tile = Tile(z: MapMaker.zooms.upperBound, x: Int(place.x) / MapFile.units / 2, y: Int(place.y) / MapFile.units / 2)
        // Perhaps it lies here already, and was not meant for the watch.
        if let id = state.withLock({ state in state.files.first { $0.value.content(of: tile) != nil }?.key }) {
            change { Self.bring(id, &$0) }
            return .done
        }
        let area = AreaMaker.area(around: place)
        let known = state.withLock { state -> Message.Making? in
            if let failure = state.failure, failure.area == area {
                state.failure = nil  // asked again, it is another try
                return .failed(failure.error)
            }
            return state.making.flatMap { $0.area == area ? .share($0.share) : nil }
        }
        if let known { return known }
        begin(around: place)
        return .share(0)
    }

    @discardableResult
    private func begin(around place: Point, _ listener: (@Sendable (Double) -> Void)? = nil) -> Task<MapInfo, any Error> {
        let maker = AreaMaker(around: place, over: web)
        return state.withLock { state in
            if let making = state.making, making.area == maker.area {
                if let listener { state.making?.listeners.append(listener) }
                return making.task
            }
            state.making?.task.cancel()
            state.failure = nil
            let task = Task { try await self.run(maker) }
            state.making = Making(area: maker.area, task: task, listeners: listener.map { [$0] } ?? [])
            return task
        }
    }

    private func run(_ maker: AreaMaker) async throws -> MapInfo {
        let start = Date.now
        do {
            let file = try await maker.make { [weak self] in self?.isAt($0, maker.area) }
            let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: place) }
            guard (try? file.write(to: place)) != nil, let info = try? add(place, isFirst: true) else { throw AreaError.notKept }
            tell(.note("Made a map: \(info.bytes / 1000) KB in \(Int(Date.now.timeIntervalSince(start).rounded())) s"))
            end(maker.area, nil)
            return info
        } catch {
            let reason = error as? AreaError
            tell(.note("No map made: \(reason.map { "\($0)" } ?? "stopped") after \(Int(Date.now.timeIntervalSince(start).rounded())) s"))
            end(maker.area, reason)
            throw error
        }
    }

    private func isAt(_ share: Double, _ area: Rectangle) {
        let (listeners, isNews) = state.withLock { state in
            guard let making = state.making, making.area == area else { return ([@Sendable (Double) -> Void](), false) }
            state.making?.share = share
            return (making.listeners, Int(share * 100) > Int(making.share * 100))
        }
        listeners.forEach { $0(share) }
        if isNews { tell(.changed) }
    }

    private func end(_ area: Rectangle, _ error: AreaError?) {
        state.withLock { state in
            guard state.making?.area == area else { return }
            state.making = nil
            state.failure = error.map { (area, $0) }
        }
        tell(.changed)
    }

    // MARK: Inside

    /// To the watch, before all others: what does not fit is something else then.
    private static func bring(_ id: String, _ state: inout State) {
        state.memory.maps.removeAll { $0.id == id }
        state.memory.maps.insert(.init(id: id, isForWatch: true), at: 0)
        state.memory.leaving.remove(id)
    }

    /// How many zoom levels of each map belong on the watch: map by map, from far to near, as long as they fit.
    private func levels(_ state: inout State) -> [String: Int] {
        let watch = state.memory.watch
        // What it holds of maps this phone does not know (the app was installed anew) stays there and takes room.
        var known = 0
        for (id, count) in watch.blocks {
            guard let file = state.files[id] else { continue }
            let through = Self.blocks(of: file, &state).through
            known += file.rectangles.indices.reduce(0) { through[$1] <= count ? $0 + file.size(ofLevel: $1) : $0 }
        }
        let strangers = watch.blocks.keys.contains { state.files[$0] == nil && !state.memory.leaving.contains($0) }
        var left = room - (strangers ? max(0, watch.bytes - known) : 0)
        var levels: [String: Int] = [:]
        for entry in state.memory.maps where entry.isForWatch {
            guard let file = state.files[entry.id] else { continue }
            var count = 0
            for row in file.rectangles.indices {
                let size = file.size(ofLevel: row)
                guard size <= left else { break }
                left -= size
                count += 1
            }
            levels[entry.id] = count
        }
        return levels
    }

    private static func blocks(of file: MapFile, _ state: inout State) -> Blocks {
        let size = state.memory.watch.blockSize
        if let known = state.blocks[file.info.id], known.size == size { return known.blocks }
        let blocks = Blocks(of: file, size: size)
        state.blocks[file.info.id] = (size, blocks)
        return blocks
    }

    /// Every map shows a tile completely, so any will do; the newest knows most.
    private static func newest(_ tile: Tile, _ files: [String: MapFile]) -> Data? {
        let found = files.values.compactMap { file in file.content(of: tile).map { (info: file.info, content: $0) } }
        return found.max { ($0.info.made, $0.info.id) < ($1.info.made, $1.info.id) }?.content
    }

    /// The map is gone here, and leaves the watch when it next asks.
    private static func forget(_ id: String, _ state: inout State) {
        (state.files[id], state.blocks[id], state.reached[id]) = (nil, nil, nil)
        state.memory.leaving.insert(id)
    }

    /// `0a1b2c3d.41,99aabbcc.7`: finished blocks per map.
    private static func progress(_ text: String) -> [String: Int]? {
        var blocks: [String: Int] = [:]
        for part in text.split(separator: ",") {
            let halves = part.split(separator: ".")
            guard halves.count == 2, let count = Int(halves[1]) else { return nil }
            blocks[String(halves[0])] = count
        }
        return blocks
    }

    /// `16.17549.25885,16.17550.25885`
    private static func tiles(_ text: String) -> [Tile]? {
        let tiles = text.split(separator: ",").prefix(255).map { $0.split(separator: ".").compactMap { UInt16($0) } }
        guard !tiles.isEmpty, tiles.allSatisfy({ $0.count == 3 && $0[0] <= UInt8.max }) else { return nil }
        return tiles.map { Tile(z: Int($0[0]), x: Int($0[1]), y: Int($0[2])) }
    }

    private static func isPlain(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || " +.,:=-_".contains(character))
    }

    private func change(_ body: (inout State) -> Void) {
        let saved = state.withLock { state in
            body(&state)
            return try? JSONEncoder().encode(state.memory)
        }
        // Lost only if the disk is full; then the next launch shows an older state.
        try? saved?.write(to: Self.memory(in: folder), options: .atomic)
        tell(.changed)
    }

    private func tell(_ event: ShelfEvent) {
        for listener in state.withLock({ Array($0.listeners.values) }) { listener.yield(event) }
    }

    private static func memory(in folder: URL) -> URL { folder.appending(path: "shelf.json") }
    private static func file(_ id: String, in folder: URL) -> URL { folder.appending(path: "\(id).outmap") }
}
