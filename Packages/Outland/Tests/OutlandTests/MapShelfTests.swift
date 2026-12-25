import AppSources
import Foundation
import Testing
import WatchLink
@testable import Outland

/// A shelf in a folder of its own, which goes with it.
final class Desk {
    let folder = FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)")
    private(set) var shelf: MapShelf
    private let triesPacking: Bool

    init(room: Int = 9_000_000, triesPacking: Bool = false) throws {
        shelf = try MapShelf(folder: folder, room: room, web: NoWeb(), triesPacking: triesPacking)
        self.triesPacking = triesPacking
    }

    func reopen() throws { shelf = try MapShelf(folder: folder, web: NoWeb(), triesPacking: triesPacking) }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// Tests never reach the internet.
struct NoWeb: Web {
    func content(of url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
    func file(from _: URL, progress _: @escaping @Sendable (Int) -> Void) async throws -> URL { throw URLError(.unsupportedURL) }
}

struct MapShelfTests {
    @Test func bringsAMapToTheWatch() throws {
        let desk = try Desk(), map = MadeUpMap()
        #expect(!desk.shelf.isWaitingForWatch)
        let info = try desk.shelf.add(try map.write())
        #expect(info.id == "a1b2c3d4" && info.name == "Test" && info.credits == ["Nobody"])
        #expect(desk.shelf.maps.map(\.state) == [.waiting] && desk.shelf.isWaitingForWatch)

        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        #expect(watch.planned.map(\.name) == ["Test"])
        #expect(watch.planned.first?.bytes == map.tiles.values.reduce(0) { $0 + $1.count })
        watch.load(1)
        #expect(watch.tiles.keys.allSatisfy { $0.z == 14 }, "the far zoom level comes first")
        watch.load(2)
        guard case .sending(let share)? = desk.shelf.maps.first?.state else { Issue.record("not sending"); return }
        #expect(share > 0 && share < 1)
        watch.load()
        #expect(watch.tiles == map.tiles)
        #expect(watch.largestBlock <= 6000)
        watch.askPlan()
        #expect(desk.shelf.maps.map(\.state) == [.onWatch] && !desk.shelf.isWaitingForWatch)
        let hasMore = watch.load(1)
        #expect(!hasMore)
    }

    /// Finished blocks stay, whatever happened in between.
    @Test(arguments: [1000, 2500, 6000, 30_000])
    func goesOnAfterAPause(size: Int) throws {
        let desk = try Desk(), map = MadeUpMap()
        try desk.shelf.add(try map.write())
        var watch = PretendWatch(desk.shelf)
        watch.size = size
        var pauses = 0
        repeat {
            try desk.reopen()
            var next = PretendWatch(desk.shelf)
            (next.size, next.tiles, next.blocks) = (size, watch.tiles, watch.blocks)
            next.askPlan()
            watch = next
            pauses += 1
        } while watch.load(1)
        #expect(watch.tiles == map.tiles && watch.largestBlock <= size)
        #expect(pauses > 1)
    }

    @Test func removesOnlyWhatWasRemovedHere() throws {
        let desk = try Desk(), one = MadeUpMap(id: 0x1111_1111)
        try desk.shelf.add(try one.write())
        var watch = PretendWatch(desk.shelf)
        watch.blocks = ["99aabbcc": 12]  // from another phone, or from before the app was installed anew
        watch.askPlan()
        #expect(watch.removed.isEmpty)
        watch.load()
        desk.shelf.remove("11111111")
        #expect(desk.shelf.maps.isEmpty)
        try desk.reopen()
        watch = { var next = PretendWatch(desk.shelf); next.blocks = watch.blocks; return next }()
        watch.askPlan()
        #expect(watch.removed == ["11111111"] && watch.planned.isEmpty)
        #expect(watch.blocks == ["99aabbcc": 12])
        watch.askPlan()
        #expect(watch.removed.isEmpty, "said once it is gone")
    }

    @Test func leavesAMapOnThePhoneWhenAsked() throws {
        let desk = try Desk(), map = MadeUpMap()
        try desk.shelf.add(try map.write())
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        watch.load()
        desk.shelf.setForWatch("a1b2c3d4", false)
        #expect(desk.shelf.maps.map(\.state) == [.onPhone])
        watch.askPlan()
        #expect(watch.removed == ["a1b2c3d4"] && watch.planned.isEmpty)
        let tile = Tile(z: 16, x: 4387 * 4, y: 6470 * 4)
        #expect(PretendWatch.tiles(watch.bytes("tiles?size=6000&t=16.\(tile.x).\(tile.y)")!).first?.1 == map.content(tile),
                "single pieces still come")
        desk.shelf.setForWatch("a1b2c3d4", true)
        watch.askPlan()
        #expect(watch.removed.isEmpty && watch.planned.count == 1)
    }

    /// Whole zoom levels from far to near, map by map.
    @Test func plansWhatFits() throws {
        let map = MadeUpMap(size: { _ in 1000 })  // 4, 16 and 64 tiles
        let desk = try Desk(room: 25_000)
        try desk.shelf.add(try map.write())
        try desk.shelf.add(try MadeUpMap(name: "Other", id: 2, columns: 5000...5001, size: { _ in 1000 }).write())
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        #expect(watch.planned.map { $0.levels.map(\.rectangle.z) } == [[14, 15], [14]])
        #expect(desk.shelf.maps.map(\.isWhole) == [false, false])
        watch.load()
        #expect(watch.tiles.count == 24)
        watch.askPlan()
        #expect(desk.shelf.maps.map(\.state) == [.onWatch, .onWatch])

        desk.shelf.remove("a1b2c3d4")
        watch.askPlan()
        #expect(watch.planned.map { $0.levels.map(\.rectangle.z) } == [[14, 15]], "room for more of the other")
        let hasMore = watch.load(1)
        #expect(hasMore)
    }

    @Test func keepsOnThePhoneWhatDoesNotFitAtAll() throws {
        let desk = try Desk(room: 3000)
        try desk.shelf.add(try MadeUpMap(size: { _ in 1000 }).write())
        #expect(desk.shelf.maps.map(\.state) == [.onPhone] && desk.shelf.maps.map(\.isForWatch) == [true])
        #expect(!desk.shelf.isWaitingForWatch)
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        #expect(watch.planned.isEmpty)
    }

    /// The watch keeps a map until it is told to remove it. When a new one needs the room, the last in order makes it.
    @Test func makesRoomOnAFullWatch() throws {
        let desk = try Desk(room: 45_000)
        let first = MadeUpMap(size: { _ in 1000 })
        let last = MadeUpMap(name: "Last", id: 2, columns: 5000...5001, size: { _ in 1000 })
        try desk.shelf.add(try first.write())
        try desk.shelf.add(try last.write())
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        watch.load()
        watch.askPlan()
        #expect(watch.tiles.count == 40 && watch.removed.isEmpty)

        try desk.shelf.add(try MadeUpMap(name: "New", id: 3, columns: 6000...6001, size: { _ in 1000 }).write())
        // Asked for where the wearer is, it goes before the others.
        _ = watch.bytes("area?x=\(6000 * 4 * 255 + 9)&y=\(6470 * 4 * 255 + 9)&app=11")
        watch.askPlan()
        #expect(watch.removed == ["00000002"], "the other one is not in the way")
        #expect(watch.planned.map(\.name) == ["New", "Test", "Last"])
        #expect(watch.planned.map { $0.levels.map(\.rectangle.z) } == [[14, 15], [14, 15], [14]])
        watch.tiles = watch.tiles.filter { last.tiles[$0.key] == nil }
        let before = watch.loaded
        watch.load()
        #expect(watch.loaded - before == 24_000 && watch.tiles.count == 44)
        watch.askPlan()
        #expect(watch.removed.isEmpty && !desk.shelf.isWaitingForWatch)
        let hasMore = watch.load(1)
        #expect(!hasMore)
    }

    /// Maps this phone does not know stay on the watch and take their room.
    @Test func countsStrangersOnTheWatch() throws {
        let desk = try Desk(room: 25_000)
        try desk.shelf.add(try MadeUpMap(size: { _ in 1000 }).write())
        var watch = PretendWatch(desk.shelf)
        watch.blocks = ["99aabbcc": 3]
        watch.tiles = [Tile(z: 12, x: 1, y: 1): Data(count: 20_000)]
        watch.askPlan()
        #expect(watch.planned.map { $0.levels.map(\.rectangle.z) } == [[14]])
    }

    /// Two maps show the same place. Each brings what was planned for it, never more: the watch has no room for that.
    @Test func keepsOverlappingMapsApart() throws {
        let small = MadeUpMap(name: "Small", id: 1, size: { _ in 300 })
        let large = MadeUpMap(name: "Large", id: 2, columns: 4386...4390, size: { _ in 2500 })
        for maps in [[small, large], [large, small]] {
            let desk = try Desk()
            for map in maps { try desk.shelf.add(try map.write()) }
            var watch = PretendWatch(desk.shelf)
            watch.askPlan()
            watch.load()
            #expect(watch.largestBlock <= 6000)
            #expect(watch.loaded == watch.planned.reduce(0) { $0 + $1.bytes })
            #expect(Set(watch.tiles.keys) == Set(small.tiles.keys).union(large.tiles.keys))
        }
    }

    @Test func takesSinglePiecesFromTheNewestMap() throws {
        let desk = try Desk(), tile = Tile(z: 14, x: 4387, y: 6470)
        for (day, mark) in [("2026-12-23", 1), ("2027-01-02", 2), ("2026-12-30", 3)] as [(String, UInt8)] {
            try desk.shelf.add(try MadeUpMap(name: day, made: day, id: UInt32(mark), mark: mark).write())
        }
        let answer = PretendWatch(desk.shelf).bytes("tiles?size=6000&t=14.\(tile.x).\(tile.y)")!
        #expect(PretendWatch.tiles(answer).first?.1.first == 2)
    }

    /// A newer version of a map: the old one goes, the new one comes, in its place and with the choice made for it.
    @Test func replacesAnOlderVersion() throws {
        let desk = try Desk()
        try desk.shelf.add(try MadeUpMap(id: 1).write())
        try desk.shelf.add(try MadeUpMap(name: "Other", id: 2, columns: 5000...5000).write())
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        watch.load()
        watch.askPlan()
        let new = MadeUpMap(made: "2027-01-02", id: 3, mark: 2)
        try desk.shelf.add(try new.write())
        #expect(desk.shelf.maps.map(\.id) == ["00000003", "00000002"])
        #expect(desk.shelf.maps.map(\.state) == [.waiting, .onWatch])
        watch.askPlan()
        #expect(watch.removed == ["00000001"] && watch.planned.map(\.id) == ["00000003", "00000002"])
        watch.load()
        for (tile, content) in new.tiles { #expect(watch.tiles[tile] == content) }

        desk.shelf.setForWatch("00000003", false)
        try desk.shelf.add(try MadeUpMap(made: "2027-01-03", id: 4).write())
        #expect(desk.shelf.maps.map(\.isForWatch) == [false, true])
        try desk.reopen()
        #expect(desk.shelf.maps.map(\.id) == ["00000004", "00000002"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: desk.folder.path).filter { $0.hasSuffix(".outmap") }.count == 2)
    }

    @Test func handsOverSinglePieces() throws {
        let desk = try Desk(), map = MadeUpMap(size: { $0.x % 2 == 0 ? 900 : 0 })
        try desk.shelf.add(try map.write())
        let watch = PretendWatch(desk.shelf)
        let (x, y) = (4387 * 4, 6470 * 4)
        let some = PretendWatch.tiles(watch.bytes("tiles?size=2000&t=16.\(x).\(y),16.\(x + 1).\(y),16.1.1,16.\(x + 2).\(y),16.\(x + 4).\(y)")!)
        #expect(some.map(\.0.x) == [x, x + 1, 1, x + 2], "the last did not fit")
        #expect(some.map(\.1.count) == [900, 0, 0, 900], "nothing there, and no map there")
        #expect(PretendWatch.tiles(watch.bytes("tiles?size=1000&t=16.\(x).\(y)")!).count == 1)
        let large = try Desk()
        try large.shelf.add(try MadeUpMap(size: { _ in 5000 }).write())
        #expect(PretendWatch.tiles(PretendWatch(large.shelf).bytes("tiles?size=1000&t=16.\(x).\(y)")!).first?.1.count == 5000,
                "one always comes")
    }

    @Test func passesOnWhatTheWatchMeasured() async throws {
        let desk = try Desk()
        var events = desk.shelf.events().makeAsyncIterator()
        #expect(PretendWatch(desk.shelf).bytes("note?text=map+4B+31s") == [0x4E, 1])
        #expect(await events.next() == .note("map+4B+31s"))
        for bad in ["a%0Ab", "%3Cb%3E", String(repeating: "x", count: 201)] {
            #expect(PretendWatch(desk.shelf).ask("note?text=\(bad)") == .status(400))
        }
    }

    @Test func refusesNonsense() throws {
        let desk = try Desk()
        try desk.shelf.add(try MadeUpMap().write())
        let watch = PretendWatch(desk.shelf)
        for bad in ["plan", "plan?size=x&have=", "plan?size=6000&have=abc", "block?map=a1b2c3d4&size=6000",
                    "tiles?size=6000", "tiles?size=6000&t=", "tiles?size=6000&t=16.1", "tiles?size=6000&t=999.1.1"] {
            #expect(watch.ask(bad) == .status(400), "\(bad)")
        }
        for missing in ["", "other", "block?map=a1b2c3d4&n=999&size=6000", "block?map=a1b2c3d4&n=-1&size=6000",
                        "block?map=ffffffff&n=0&size=6000"] {
            #expect(watch.ask(missing) == .status(404), "\(missing)")
        }
        #expect(desk.shelf.answer(WebRequest(id: 1, address: "https://outland.invalid/2/plan?size=6000&have=")) == .status(404))
        #expect(desk.shelf.answer(WebRequest(id: 1, address: "https://example.com/1/plan?size=6000&have=")) == .status(400))
    }
}

struct PackingTests {
    /// Outland on a watch: what it asks, what it can read, and what it says about packed answers.
    private struct Watch {
        let shelf: MapShelf
        var reads: Set<Packing> = []
        var takesPacked = true
        var app = 14
        /// What it says about an answer that it cannot read; nil when it was closed at that moment.
        var refusal: String? = "error+-400+times+1"

        func ask(_ what: String) -> WebAnswer {
            shelf.answer(WebRequest(id: 1, address: "https://outland.invalid/1/" + what, takesPacked: takesPacked))
        }

        /// Sends a note, and those that follow from its answers. What the answers were packed with.
        @discardableResult
        func note(_ text: String = "zoom+1x20-20") -> [Packing] {
            guard case .packed(let content, let way) = ask("note?text=\(text)") else { return [] }
            let bytes = [UInt8](Data(base64Encoded: content)!)
            #expect(bytes.prefix(2) == [0x4E, 1] && bytes.count == 3)
            guard let word = reads.contains(way) ? "unpacked+\(bytes[2])" : refusal else { return [way] }
            return [way] + note(word)
        }

        func plan() { _ = ask("plan?size=5000&have=&used=0&app=\(app)") }
    }

    private func desk() throws -> Desk {
        let desk = try Desk(triesPacking: true)
        try desk.shelf.add(try MadeUpMap().write())
        return desk
    }

    @Test func packsNothingUnlessTold() throws {
        let desk = try Desk(), watch = Watch(shelf: desk.shelf, reads: Set(Packing.allCases))
        watch.plan()
        #expect(watch.ask("note?text=gps+34s+all") == .text(Data([0x4E, 1]).base64EncodedString()))
    }

    /// What is tried, from one start of the phone's app to the next.
    private func tries(_ starts: Int, reads: Set<Packing> = [], refusal: String? = "error+-400+times+1") throws -> [[Packing]] {
        let desk = try desk()
        return try (0..<starts).map { _ in
            let watch = Watch(shelf: desk.shelf, reads: reads, refusal: refusal)
            watch.plan()
            let ways = watch.note()
            if refusal == nil { #expect(watch.note().isEmpty, "one try at a time") }
            try desk.reopen()
            return ways
        }
    }

    @Test func triesOneWayAfterTheOtherUntilOneIsRead() throws {
        #expect(try tries(2, reads: [.zlib]) == [[.zlib], []])
        #expect(try tries(2, reads: [.smallZlib]) == [[.zlib, .gzip, .smallZlib], []])
        #expect(try tries(2, reads: [.gzip]) == [[.zlib, .gzip], []])
        #expect(try tries(2) == [[.zlib, .gzip, .smallZlib], []])
    }

    @Test func neverTriesAgainAfterACrash() throws {
        #expect(try tries(3, refusal: "ended+early+14") == [[.zlib], [], []])
    }

    /// Somebody closed Outland, or the watch dropped the answer.
    @Test(arguments: [nil, "error+-2+times+1"]) func triesTwiceWithoutWordFromTheWatch(word: String?) throws {
        #expect(try tries(7, refusal: word) == [[.zlib], [.zlib], [.gzip], [.gzip], [.smallZlib], [.smallZlib], []])
    }

    @Test func triesAgainWhatDidNotArrive() throws {
        #expect(try tries(4, refusal: "error+-104+times+2") == [[.zlib], [.zlib], [.zlib], [.zlib]])
    }

    /// The app of 24 December had tried once and heard nothing. That is in the file and must not count.
    @Test func startsAnewAfterTheOldTrial() throws {
        let desk = try desk(), file = desk.folder.appending(path: "shelf.json")
        var saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        saved["trial"] = ["left": ["zlib", "gzip", "smallZlib"], "isOpen": true]
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        try desk.reopen()
        #expect(desk.shelf.maps.count == 1)
        let watch = Watch(shelf: desk.shelf, reads: [.zlib])
        watch.plan()
        #expect(watch.note() == [.zlib])
    }

    @Test func neverPacksMaps() throws {
        let watch = Watch(shelf: try desk().shelf, reads: [.zlib])
        watch.plan()
        #expect(watch.note() == [.zlib])
        guard case .text(let text) = watch.ask("block?map=a1b2c3d4&n=0&size=5000") else { return #expect(Bool(false)) }
        #expect(text.count > 500)
    }

    @Test func leavesThoseAloneThatCannot() throws {
        for (takesPacked, app) in [(false, 14), (true, 13)] {
            let watch = Watch(shelf: try desk().shelf, reads: Set(Packing.allCases), takesPacked: takesPacked, app: app)
            watch.plan()
            #expect(watch.note().isEmpty)
        }
    }

    @Test func tellsTheJournal() async throws {
        let desk = try desk(), watch = Watch(shelf: desk.shelf, reads: [.zlib])
        var events = desk.shelf.events().makeAsyncIterator(), notes: [String] = []
        watch.plan()
        watch.note()
        while notes.last?.contains("reads packed") != true { if case .note(let text)? = await events.next() { notes.append(text) } }
        #expect(notes == ["zoom+1x20-20", "The watch asks for packed answers", "A packed answer goes to the watch (zlib)", "unpacked+1",
                          "The watch reads packed answers (zlib)"])
    }

    /// What an older version of the app wrote down lacks everything about packing.
    @Test func findsTheMapsOfAnOlderVersion() throws {
        let desk = try desk(), file = desk.folder.appending(path: "shelf.json")
        var saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        saved["packing"] = nil
        var watch = try #require(saved["watch"] as? [String: Any])
        watch["app"] = nil
        saved["watch"] = watch
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        try desk.reopen()
        #expect(desk.shelf.maps.map(\.id) == ["a1b2c3d4"])
    }
}

struct MapFileTests {
    /// Written by `maps/tools/build_map_pack.py`, so that the two sides cannot drift apart.
    @Test func readsWhatTheMapMakerWrites() throws {
        let url = try #require(Bundle.module.url(forResource: "tiny", withExtension: "outmap"))
        let map = try MapFile(url)
        #expect(map.isSound && map.info.name == "Tiny" && map.info.region == "Nowhere" && map.info.credits.count == 1)
        #expect(map.rectangles.map(\.z) == [12, 13, 14, 15])
        #expect(map.look.zoom == 14)
        let found = map.rectangles.enumerated().flatMap { row, rectangle in
            (0..<rectangle.count).map { rectangle.tile(at: $0) }.filter { map.content(of: $0)?.isEmpty == false }
        }
        #expect(!found.isEmpty)
        for tile in found { #expect(map.content(of: tile)?.prefix(3).elementsEqual([0x57, 2, UInt8(tile.z)]) == true) }
        #expect(map.content(of: Tile(z: 16, x: 0, y: 0)) == nil)
    }

    @Test func refusesDamagedFiles() throws {
        let desk = try Desk(), good = MadeUpMap().bytes()
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        for length in [0, 3, 15, 16, 40, 300, good.count / 2, good.count - 1] {
            try good.prefix(length).write(to: url)
            #expect(throws: MapError.damaged) { try desk.shelf.add(url) }
        }
        var newer = good
        newer[4] = 2
        try newer.write(to: url)
        #expect(throws: MapError.tooNew) { try desk.shelf.add(url) }
        // A place that is nowhere on earth.
        for nonsense in ["-4476016", "99999999999"] {
            var bad = good
            let start = try #require(good.range(of: Data(#""look":["#.utf8))).upperBound, end = try #require(good[start...].firstIndex(of: UInt8(ascii: ",")))
            bad.replaceSubrange(start..<end, with: Data(nonsense.utf8))
            bad.replaceSubrange(12..<16, with: withUnsafeBytes(of: UInt32(bad[12..<16].reduce(0) { $0 << 8 | Int($1) } + bad.count - good.count).bigEndian) { Data($0) })
            try bad.write(to: url)
            #expect(throws: MapError.damaged) { try desk.shelf.add(url) }
        }
        var numbers = SystemRandomNumberGenerator()
        for _ in 0..<500 {  // refused or taken, but never a crash
            var bad = good
            for _ in 0..<3 { bad[Int.random(in: 0..<900, using: &numbers)] = .random(in: 0...255, using: &numbers) }
            try bad.write(to: url)
            if let info = try? desk.shelf.add(url) {
                var watch = PretendWatch(desk.shelf)
                watch.askPlan()
                desk.shelf.remove(info.id)
            }
        }
        #expect(desk.shelf.maps.isEmpty)
    }
}

struct MapCatalogTests {
    /// One page of the web.
    private struct OnePage: Web {
        let data: Data?

        func content(of url: URL) async throws -> Data {
            guard let data else { throw URLError(.timedOut) }
            return data
        }

        func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
            let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try await content(of: url).write(to: place)
            return place
        }
    }

    private static let address = URL(string: "https://apps.example/maps/list.json")!

    private func catalog(_ maps: String) throws -> MapCatalog {
        try MapCatalog(Data(#"{"format":1,"maps":[\#(maps)]}"#.utf8), from: Self.address)
    }

    private func entry(_ name: String, _ region: String, sha: String = "00", bytes: Int = 1) -> String {
        #"{"id":"a1b2c3d4","name":"\#(name)","region":"\#(region)","bounds":[1,2,3,4],"url":"a.outmap","bytes":\#(bytes),"sha256":"\#(sha)"}"#
    }

    @Test func findsMapsByTheirWords() throws {
        let maps = try catalog([entry("Walnut Bald", "Northwood National Forest"), entry("Höhe", "Black Forest"),
                                entry("Copperton Dome", "Great Misty Mountains")].joined(separator: ","))
        #expect(maps.maps.first?.file.url.absoluteString == "https://apps.example/maps/a.outmap")
        #expect(maps.search("").count == 3 && maps.search("forest").count == 2)
        #expect(maps.search("nort WAL").map(\.name) == ["Walnut Bald"] && maps.search("hohe").count == 1)
        #expect(maps.search("ald").isEmpty && maps.search("walnut misty").isEmpty)
    }

    @Test func findsNewerVersions() throws {
        let offer = try catalog(entry("Test", "Somewhere").replacingOccurrences(of: #""bounds""#, with: #""made":"2027-01-02","bounds""#))
        let desk = try Desk()
        let old = try desk.shelf.add(try MadeUpMap(id: 1).write())
        #expect(offer.update(of: old)?.id == "a1b2c3d4")
        let same = try desk.shelf.add(try MadeUpMap(made: "2027-01-02").write())
        #expect(same.id == "a1b2c3d4" && offer.update(of: same) == nil)
        let newer = try desk.shelf.add(try MadeUpMap(made: "2027-02-01", id: 9).write())
        #expect(offer.update(of: newer) == nil, "never back to an older one")
        var own = old
        own.isOwn = true
        #expect(offer.update(of: own) == nil, "made here, whatever its name")
    }

    @Test func saysWhatIsWrong() async {
        await #expect(throws: SourceError.unreachable) { try await MapCatalog(from: Self.address, over: OnePage(data: nil)) }
        #expect(throws: SourceError.notASource) { try MapCatalog(Data("<html>".utf8), from: Self.address) }
        #expect(throws: SourceError.tooNew) { try MapCatalog(Data(#"{"format":2}"#.utf8), from: Self.address) }
    }

    @Test func bringsAMapHome() async throws {
        let desk = try Desk(), url = try #require(Bundle.module.url(forResource: "tiny", withExtension: "outmap"))
        let file = try Data(contentsOf: url)
        let sha = "413cfe27c4a97fd68d7c924140350a8c8a892289907332a8b2caa1e5faf8052f"
        let good = try catalog(entry("Tiny", "Nowhere", sha: sha, bytes: file.count)).maps[0]
        let info = try await desk.shelf.get(good, over: OnePage(data: file))
        #expect(info.name == "Tiny" && desk.shelf.maps.map(\.state) == [.waiting])
        await #expect(throws: SourceError.damaged) { try await desk.shelf.get(good, over: OnePage(data: file.dropLast())) }
        await #expect(throws: SourceError.unreachable) { try await desk.shelf.get(good, over: OnePage(data: nil)) }
        #expect(desk.shelf.maps.count == 1)
    }
}
