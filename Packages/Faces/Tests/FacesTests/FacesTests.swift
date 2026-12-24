import AppSources
import Foundation
import Testing
import WatchLink
@testable import Faces

/// The list the app comes with.
let builtIn = try! Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../../../Resources/Faces/list.json").standardized)

struct BytesTests {
    struct File: Decodable {
        struct Design: Decodable { var face: String, slots: [String: String], black: Bool, hours: Int, bytes: String }
        struct Values: Decodable {
            struct Event: Decodable { var at: Int, name: String }
            struct Zone: Decodable { var name: String, offset: Int }
            var event: Event?
            var zone: Zone?
            var bytes: String
        }
        var designs: [Design], values: [Values]
    }

    let file: File

    init() throws {
        let address = try #require(Bundle.module.url(forResource: "bytes", withExtension: "json"))
        file = try JSONDecoder().decode(File.self, from: Data(contentsOf: address))
    }

    @Test func designsAreWrittenAsTheirOwnToolWritesThem() throws {
        let designs = try #require(FaceDesign.list(builtIn)).designs
        #expect(Set(designs.map(\.id)) == Set(file.designs.map(\.face)))
        for sample in file.designs {
            let design = try #require(designs.first { $0.id == sample.face })
            let payload = try design.payload(FaceChoices(slots: sample.slots, isBlack: sample.black), is12Hour: sample.hours == 12, number: 1)
            #expect(Data(FaceAnswer.bytes(design: payload, values: nil)).base64EncodedString() == sample.bytes, "\(sample.face)")
        }
    }

    @Test func valuesToo() throws {
        for sample in file.values {
            var payload = try FaceValues(event: sample.event.map { .init(at: $0.at, name: $0.name) }).payload()
            if let zone = sample.zone {
                // The offset is the city's of today, so the sample's is put in its place.
                var values = FaceValues(event: sample.event.map { .init(at: $0.at, name: $0.name) })
                values.city = FaceCity(name: zone.name, zone: "GMT")
                payload = try values.payload()
                let at = payload.count - zone.name.utf8.count - 3
                payload.replaceSubrange(at..<at + 2, with: [UInt8(truncatingIfNeeded: zone.offset >> 8), UInt8(truncatingIfNeeded: zone.offset)])
            }
            #expect(Data(FaceAnswer.bytes(design: nil, values: payload)).base64EncodedString() == sample.bytes)
        }
    }

    @Test func aLongNameIsCutBetweenCharacters() throws {
        let payload = try FaceValues(event: .init(at: 1, name: String(repeating: "🦷", count: 40))).payload()
        #expect(payload[5] == 60)
        #expect(String(validating: payload[6...], as: UTF8.self)?.count == 15)
    }

    @Test func aBrokenDesignIsLeftOut() throws {
        let list = Data(#"{"format":1,"faces":[{"face":1,"id":"a","name":"A","needs":1,"elements":[{"draw":"spiral","at":[1,2]}]},{"face":1,"id":"b","name":"B","needs":1,"elements":[{"draw":"disc","at":[88,300],"radius":3}]},{"face":1,"id":"c","name":"C","needs":1,"elements":[{"draw":"disc","at":[88,88],"radius":3}]}]}"#.utf8)
        #expect(FaceDesign.list(list)?.designs.map(\.id) == ["c"])
    }
}

/// The watch's half of the talk: it asks, and shows what it gets.
private final class PretendWatch {
    var face: String
    var build: Int
    let takesFaces: Bool
    var values: [UInt8]?
    /// What it says about drawing the face it has: `&bad=…` or `&slow=…`.
    var fuse = ""

    init(face: String = "dial.1", build: Int = 1, takesFaces: Bool = true) {
        (self.face, self.build, self.takesFaces) = (face, build, takesFaces)
    }

    /// Whether a face came.
    @discardableResult
    func ask(_ shelf: FaceShelf, event: FaceValues.Event? = nil, home: [FaceHome] = []) -> Bool {
        let request = WebRequest(id: 1, address: "https://face.invalid/1/now?face=\(face)&build=\(build)\(fuse)")
        values = nil
        guard case .text(let text) = shelf.answer(request, values: FaceValues(event: event, home: home)), let data = Data(base64Encoded: text) else { return false }
        var rest = [UInt8](data)[3...], hasFace = false
        while let kind = rest.popFirst() {
            let length = Int(rest.removeFirst()) << 8 | Int(rest.removeFirst()), body = Array(rest.prefix(length))
            rest = rest.dropFirst(length)
            guard kind == UInt8(ascii: "D") else { values = body; continue }
            hasFace = true
            if takesFaces { face = String(decoding: body[3..<3 + Int(body[2])], as: UTF8.self) + ".\(body[1])" }
        }
        return hasFace
    }
}

private struct OnePage: Web {
    var data: Data
    func content(of address: URL) async throws -> Data { data }
    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL { throw SourceError.unreachable }
}

struct FaceShelfTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    func open() -> FaceShelf { FaceShelf(folder: folder, builtIn: builtIn) }

    @Test func theChosenFaceGoesToTheWatchOnceAndIsKnownToBeThere() throws {
        let shelf = open()
        let watch = PretendWatch()
        #expect(!watch.ask(shelf))
        #expect(shelf.status.stage == .none && shelf.status.shown == "dial")
        shelf.use("opera")
        #expect(shelf.status.stage == .waiting)
        #expect(watch.ask(shelf))
        #expect(shelf.status.stage == .waiting)
        #expect(!watch.ask(shelf))
        #expect(shelf.status.stage == .onWatch && shelf.status.shown == "opera")
        #expect(open().status.stage == .onWatch)
        #expect(!watch.ask(open()))
    }

    @Test func aChangeOfTheFaceOnTheWatchFollowsByItself() throws {
        let shelf = open()
        let watch = PretendWatch()
        shelf.use("opera")
        watch.ask(shelf)
        watch.ask(shelf)
        let first = watch.face
        shelf.set("battery", in: "window", of: "opera")
        #expect(shelf.status.stage == .waiting)
        #expect(watch.ask(shelf) && watch.face != first)
        watch.ask(shelf)
        #expect(shelf.status.stage == .onWatch)
        // Another design's choices, and the same choice again, change nothing on the watch.
        shelf.set("steps", in: "window", of: "dial")
        shelf.set("battery", in: "window", of: "opera")
        #expect(shelf.status.stage == .onWatch)
        shelf.set(isBlack: false, of: "opera")
        #expect(shelf.status.stage == .waiting)
        shelf.set(isBlack: true, of: "opera")
        #expect(shelf.status.stage == .onWatch)
        shelf.set(is12Hour: false, missing: [])
        #expect(shelf.status.stage == .waiting)
    }

    @Test func aFaceFromBeforeThisAppIsNotTakenForTheChosenOne() throws {
        let shelf = open()
        shelf.use("opera")
        let watch = PretendWatch(face: "opera.2")
        #expect(watch.ask(shelf) && watch.face != "opera.2")
    }

    @Test func aWatchThatDoesNotTakeItEndsAsRefused() throws {
        let shelf = open()
        shelf.use("opera")
        let watch = PretendWatch(takesFaces: false)
        for _ in 0..<3 { #expect(watch.ask(shelf)) }
        #expect(!watch.ask(shelf))
        #expect(shelf.status.stage == .refused)
        shelf.use("opera")
        #expect(shelf.status.stage == .waiting && watch.ask(shelf))
    }

    @Test(arguments: ["bad=%", "slow=%+1240"])
    func aFaceThatHoldsTheWatchUpIsNotSentAgainByItself(says: String) throws {
        let shelf = open()
        let watch = PretendWatch()
        shelf.use("opera")
        #expect(watch.ask(shelf))
        let first = watch.face
        watch.fuse = "&" + says.replacingOccurrences(of: "%", with: first)
        for _ in 0..<4 { #expect(!watch.ask(shelf)) }
        #expect(shelf.status.stage == .tooSlow && shelf.status.shown == nil && shelf.status.trouble?.hasPrefix(first) == true)
        // Chosen again it goes there as another one, because the watch keeps away from that number.
        shelf.use("opera")
        #expect(shelf.status.stage == .waiting && watch.ask(shelf) && watch.face != first)
        watch.fuse = ""
        watch.ask(shelf)
        #expect(shelf.status.stage == .onWatch && shelf.status.trouble == nil)
    }

    @Test func aFaceThatIsOnlyCalmerCountsAsThere() throws {
        let shelf = open()
        let watch = PretendWatch()
        shelf.use("opera")
        watch.ask(shelf)
        watch.fuse = "&slow=\(watch.face)+600"
        #expect(!watch.ask(shelf))
        #expect(shelf.status.stage == .onWatch && shelf.status.shown == "opera" && shelf.status.trouble == "\(watch.face) took 600 ms")
    }

    @Test func anOlderWatchFaceGetsNoDesignItCannotDraw() async throws {
        let list = Data(#"{"format":1,"faces":[{"face":1,"id":"new","name":"New","needs":3,"elements":[{"draw":"disc","at":[88,88],"radius":3}]},{"face":1,"id":"old","name":"Old","needs":1,"elements":[]}]}"#.utf8)
        let shelf = open()
        try await shelf.load(from: URL(string: "https://a.example/list.json")!, over: OnePage(data: list))
        #expect(shelf.designs.map(\.id) == ["new", "old"])
        shelf.use("new")
        let watch = PretendWatch(build: 2)
        #expect(!watch.ask(shelf))
        #expect(shelf.designs.map(\.id) == ["old"])
        watch.build = 3
        #expect(watch.ask(shelf))
        #expect(open().designs.count == 2)
    }

    @Test func aPageThatIsNoListChangesNothing() async throws {
        let shelf = open()
        await #expect(throws: SourceError.self) {
            try await shelf.load(from: URL(string: "https://a.example/")!, over: OnePage(data: Data("<html>".utf8)))
        }
        #expect(shelf.designs.count == FaceDesign.list(builtIn)?.designs.count)
    }

    @Test func valuesAreToldAndTakenBack() throws {
        let shelf = open()
        let watch = PretendWatch()
        watch.ask(shelf, event: .init(at: 600, name: "Dentist"))
        #expect(watch.values?.first == 1)
        watch.ask(shelf)
        #expect(watch.values == [0])
        watch.ask(shelf)
        #expect(watch.values == nil)
        shelf.use("world")
        watch.ask(shelf)
        #expect(watch.values?.first == 1)
    }

    @Test func aSlotShowsWhatThePhoneCanGive() throws {
        let shelf = open()
        let digits = try #require(shelf.designs.first { $0.id == "digits" })
        let slot = try #require(digits.slots.first { $0.values.first == "event" })
        #expect(shelf.choices(for: digits).slots[slot.id] == "event")
        shelf.set(is12Hour: true, missing: ["event"])
        #expect(shelf.choices(for: digits).slots[slot.id] == slot.values[1])
        shelf.set("event", in: slot.id, of: "digits")
        #expect(shelf.choices(for: digits).slots[slot.id] == "event")
        for slot in shelf.designs.flatMap(\.slots) {
            #expect(!slot.name.isEmpty && !FaceShelf.values(of: slot).isEmpty)
            #expect(FaceValue.grouped(FaceShelf.values(of: slot)).flatMap(\.words).count
                == FaceShelf.values(of: slot).filter { $0 != "none" }.count)
            #expect(!FaceShelf.values(of: slot).contains { $0.hasPrefix("home") })
        }
    }

    @Test func aValueOfTheHomeIsKeptByItsIDAndToldUnderAWatchWord() throws {
        let shelf = open()
        let digits = try #require(shelf.designs.first { $0.id == "digits" })
        let line = try #require(digits.slots.first { $0.takesHome })
        shelf.set(FaceValue.home("garage"), in: line.id, of: "digits")
        #expect(shelf.choices(for: digits).slots[line.id] == "home:garage")
        #expect(!shelf.holdsHome)  // not the face for the watch yet
        shelf.use("digits")
        #expect(shelf.holdsHome)
        let numbered = shelf.choices(for: digits).numbered(digits)
        #expect(numbered.choices.slots[line.id] == "home1")
        #expect(numbered.home == ["garage"])

        let watch = PretendWatch()
        let home = [FaceHome(id: "inside", name: "Inside", text: "68°"), FaceHome(id: "garage", name: "Garage", text: "Shut")]
        watch.ask(shelf, home: home)
        let garage: [UInt8] = [1, 40, 6, 6] + [UInt8]("Garage".utf8)
        let shut: [UInt8] = [4] + [UInt8]("Shut".utf8)
        #expect(watch.values == garage + shut)
        watch.ask(shelf, home: [FaceHome(id: "garage", name: "Garage")])
        let unknown: [UInt8] = [2] + [UInt8]("--".utf8)
        #expect(watch.values?.suffix(3).elementsEqual(unknown) == true)
        // Not offered any more, or no answer from the home: taken back.
        watch.ask(shelf, home: [home[0]])
        #expect(watch.values == [0])
        watch.ask(shelf)
        #expect(watch.values == nil)
    }

    @Test func otherAddressesAreNotAnswered() {
        #expect(open().answer(WebRequest(id: 1, address: "https://face.invalid/2/now")) == .status(404))
        #expect(open().answer(WebRequest(id: 1, address: "https://map.invalid/1/now")) == .status(404))
    }
}
