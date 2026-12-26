import AppSources
import Foundation
import Synchronization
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
private final class PretendWatch: @unchecked Sendable {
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
        guard case .text(let text) = shelf.answer(request, values: FaceValues(event: event, home: home)) else { return false }
        return take(text)
    }

    /// Reads an answer, or a parcel, which is the same.
    @discardableResult
    func take(_ text: String) -> Bool {
        guard let data = Data(base64Encoded: text) else { return false }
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

/// The options of the watch face on the watch, which takes a face out of them after it was asked `asks` times.
/// Told by a way it `hears`, it asks `shelf` for news like the real one.
private final class PretendHands: FaceHands, CustomTestStringConvertible {
    let keeps: Bool, isOld: Bool
    let hears: Mutex<(ways: [WakeWay], takesAll: Bool, shelf: FaceShelf?, told: [WakeWay])> = Mutex(([], false, nil, []))
    private let watch = PretendWatch()
    let state: Mutex<(options: [String: String], asksLeft: Int)>
    var testDescription: String { keeps ? "an old watch face" : "keeps nothing" }

    init(keeps: Bool = true, isOld: Bool = false, asks: Int = 1) {
        (self.keeps, self.isOld) = (keeps, isOld)
        state = Mutex((isOld ? [:] : ["face": "", "shown": "dial.1"], asks))
    }

    func tellApp(id: String, _ options: [String: String]) async -> Bool {
        if keeps, !isOld { state.withLock { $0.options.merge(options) { $1 } } }
        return keeps
    }

    func wakeApp(id: String, by way: WakeWay) async -> Bool {
        hears.withLock { $0.told.append(way) }
        let (isHeard, takesAll, shelf) = hears.withLock { ($0.ways.contains(way), $0.takesAll, $0.shelf) }
        if isHeard, let shelf { _ = watch.ask(shelf) }
        return isHeard || takesAll
    }

    func options(ofApp id: String) async -> [String: String]? {
        state.withLock { state in
            if state.asksLeft < .max { state.asksLeft -= 1 }
            if state.asksLeft <= 0, let text = state.options["face"], !text.isEmpty {
                let watch = PretendWatch()
                watch.take(text)
                state.options = ["face": "", "shown": watch.face]
            }
            return state.options
        }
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

    @Test func aFaceIsThereAtOnceWhenTheWatchDoesNotHaveToAsk() throws {
        let shelf = open()
        let watch = PretendWatch()
        #expect(shelf.parcel() == nil)
        shelf.use("opera")
        let parcel = try #require(shelf.parcel(values: FaceValues(event: .init(at: 600, name: "Walk"))))
        #expect(watch.take(parcel.text) && watch.face == parcel.name && watch.values?.first == 1)
        // It is the same one until the watch said that it shows it, also when it asks by itself in between.
        #expect(shelf.parcel()?.name == parcel.name && shelf.status.stage == .waiting && shelf.status.asked == nil)
        shelf.gave(parcel)
        shelf.shows(parcel.name)
        #expect(shelf.status.stage == .onWatch && shelf.status.shown == "opera" && shelf.status.asked != nil)
        #expect(shelf.parcel() == nil && !watch.ask(shelf) && open().status.stage == .onWatch)

        shelf.set(isBlack: false, of: "opera")
        let next = try #require(shelf.parcel())
        #expect(next.name != parcel.name)
        shelf.gave(next)
        watch.take(next.text)
        #expect(!watch.ask(shelf) && watch.face == next.name && shelf.status.stage == .onWatch)
        // What it shows besides ends nothing: its owner picked another face there.
        shelf.shows("")
        #expect(shelf.status.shown == nil && shelf.parcel()?.name == next.name)
    }

    @Test func handingOverEndsWhenTheWatchShowsTheFace() async throws {
        let shelf = open()
        shelf.use("opera")
        let hands = PretendHands(asks: 3), moves = Mutex<[Double]>([])
        let end = await shelf.handOver(to: hands, app: "a", values: FaceValues(), pause: .milliseconds(1)) { share in
            moves.withLock { $0.append(share) }
        }
        #expect(end == .shown && shelf.status.stage == .onWatch)
        let shares = moves.withLock { $0 }
        #expect(shares == shares.sorted() && shares.count == 4 && shares.allSatisfy { $0 < 1 })
        #expect(await shelf.handOver(to: hands, app: "a", values: FaceValues()) { _ in } == nil)
    }

    /// One that is not picked on the watch, or sleeps, takes it later: a look then finds out.
    @Test func aFaceThatDoesNotRunKeepsWhatItWasHanded() async throws {
        let shelf = open()
        shelf.use("opera")
        let hands = PretendHands(asks: .max)
        let end = await shelf.handOver(to: hands, app: "a", values: FaceValues(), patience: .milliseconds(30),
                                       pause: .milliseconds(5)) { _ in }
        #expect(end == .kept && shelf.status.stage == .waiting)
        await shelf.look(by: hands, app: "a")
        #expect(shelf.status.stage == .waiting)
        hands.state.withLock { $0.asksLeft = 0 }
        await shelf.look(by: hands, app: "a")
        #expect(shelf.status.stage == .onWatch)
    }

    /// The watch keeps nothing, or runs a watch face from before this way: it gets the face when it asks, as ever.
    @Test(arguments: [PretendHands(keeps: false), PretendHands(isOld: true)])
    private func aWatchThatTakesNoneThisWayStillAsks(_ hands: PretendHands) async throws {
        let shelf = open()
        let watch = PretendWatch()
        shelf.use("opera")
        #expect(await shelf.handOver(to: hands, app: "a", values: FaceValues(), pause: .milliseconds(1)) { _ in } == .refused)
        #expect(shelf.status.stage == .waiting && watch.ask(shelf) && !watch.ask(shelf) && shelf.status.stage == .onWatch)
    }

    /// Where the options are not taken, the watch face is told to ask, by the first way that reaches it.
    @Test(arguments: [(ways: WakeWay.allCases, told: [WakeWay.message, .message]), (ways: [.channel], told: [.message, .channel, .channel])],
          [PretendHands(keeps: false), PretendHands(isOld: true)])
    private func aWatchFaceThatIsToldToAskGetsTheFaceAtOnce(_ case: (ways: [WakeWay], told: [WakeWay]), _ kind: PretendHands) async throws {
        let shelf = open(), hands = PretendHands(keeps: kind.keeps, isOld: kind.isOld)
        hands.hears.withLock { ($0.ways, $0.shelf) = (`case`.ways, shelf) }
        shelf.use("opera")
        let moves = Mutex<[Double]>([]), words = Mutex<[String]>([])
        let end = await shelf.handOver(to: hands, app: "a", values: FaceValues(), patience: .milliseconds(200),
                                       pause: .milliseconds(3), said: { word in words.withLock { $0.append(word) } },
                                       moved: { share in moves.withLock { $0.append(share) } })
        #expect(end == .shown && shelf.status.stage == .onWatch)
        #expect(hands.hears.withLock { $0.told } == `case`.told, "once for the face, once to hear that it is there")
        #expect(moves.withLock { $0.filter { $0 < 0.6 } + $0.suffix(2) }.max() ?? 1 < 1)
        #expect(words.withLock { $0.contains { $0.contains("asked after") } })
    }

    /// The watch takes the message, and nobody there hears it: another watch face runs.
    @Test func aMessageNobodyHearsDoesNotHoldItUp() async throws {
        let shelf = open(), hands = PretendHands(keeps: false)
        hands.hears.withLock { $0.takesAll = true }
        shelf.use("opera")
        let end = await shelf.handOver(to: hands, app: "a", values: FaceValues(), patience: .milliseconds(20),
                                       pause: .milliseconds(3)) { _ in }
        #expect(end == .refused && shelf.status.stage == .waiting)
        #expect(hands.hears.withLock { $0.told } == WakeWay.allCases)
    }

    @Test func aNewChoiceEndsTheHandingOverBeforeIt() async throws {
        let shelf = open()
        shelf.use("opera")
        let hands = PretendHands(asks: .max)
        let task = Task { await shelf.handOver(to: hands, app: "a", values: FaceValues()) { _ in } }
        try await Task.sleep(for: .milliseconds(20))
        task.cancel()
        #expect(await task.value == nil && shelf.status.stage == .waiting)
    }

    @Test func aFaceTheWatchGaveUpIsNotHandedOverAgain() throws {
        let shelf = open()
        let watch = PretendWatch()
        shelf.use("opera")
        watch.ask(shelf)
        watch.fuse = "&bad=\(watch.face)"
        watch.ask(shelf)
        #expect(shelf.status.stage == .tooSlow && shelf.parcel() == nil)
        shelf.use("opera")
        #expect(shelf.parcel() != nil)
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

    @Test(arguments: [
        ("60+0+0+0", "the sensor's in all 60 looks"),
        ("60+6+25+10", "apart from the sensor's in 6 of 60 looks, by 4.2 on average, 10 at most"),
        ("60+6", nil), ("60+-1+2+3", nil), ("", nil),
    ])
    func tellsHowFarTheHeartRateIsFromTheSensors(said: String, words: String?) {
        let shelf = open()
        let watch = PretendWatch()
        watch.fuse = "&pulse=\(said)"
        watch.ask(shelf)
        #expect(shelf.status.pulse == words)
        watch.fuse = ""
        watch.ask(shelf)
        #expect(shelf.status.pulse == nil)
    }

    @Test func tellsThatTheWatchsRecordsCannotBeRead() {
        let shelf = open()
        let watch = PretendWatch()
        watch.fuse = "&day=bad"
        watch.ask(shelf)
        #expect(shelf.status.trouble == "the watch's records cannot be read")
        watch.fuse = ""
        watch.ask(shelf)
        #expect(shelf.status.trouble == nil)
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

    /// The watch's fonts have one kind of space, and an empty line is none.
    @Test func thePhonesLineGoesAlong() throws {
        #expect(try FaceValues(words: "9:30\u{202F}AM").payload() == [1, 48, 2, 7] + Array("9:30 AM".utf8))
        #expect(try FaceValues(words: "").payload() == [0])
        let shelf = open()
        shelf.use("dial")
        #expect(!shelf.holds("words"))
        shelf.set("words", in: "line", of: "dial")
        #expect(shelf.holds("words"))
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

struct WishTests {
    let designs = FaceDesign.list(builtIn)!.designs
    let home = [FaceHome(id: "g", name: "Garage door", text: "Shut"), FaceHome(id: "t", name: "Living room", text: "68°")]

    private func faces(_ words: String, missing: Set<String> = []) -> [WishedFace] {
        FaceWish(words, designs: designs, home: home).faces(of: designs, missing: missing)
    }

    /// The value in the place with this name.
    private func value(_ place: String, _ face: WishedFace) -> String? {
        face.design.slots.first { $0.name == place }.flatMap { face.choices.slots[$0.id] }
    }

    @Test func aLookValuesAndAGround() throws {
        let faces = faces("Mountains with my heart rate, sunset, white background")
        #expect(Set(faces.map(\.id)) == ["ridge", "contour"])
        for face in faces {
            #expect(face.choices.isBlack == false && face.missing.isEmpty)
            #expect(Set(face.choices.slots.values).isSuperset(of: ["pulse", "sun"]))
        }
    }

    @Test func placesAreKept() throws {
        let quartz = try #require(faces("retro: steps bottom left, moon at the top and battery in the round window").first)
        #expect(quartz.id == "quartz")
        #expect(value("Bottom left", quartz) == "steps")
        #expect(value("Top", quartz) == "moon")
        #expect(value("Round window", quartz) == "battery")
        let after = try #require(faces("retro, sunset, bottom right").first)
        #expect(value("Bottom right", after) != "sun", "its designer left the sun out there")
        #expect(after.choices.slots.values.contains("sun"))
    }

    @Test func longNamesGoBeforeShortOnes() throws {
        let digits = try #require(faces("digits, body battery").first)
        #expect(digits.choices.slots.values.contains("energy") && !digits.choices.slots.values.contains("battery"))
        let days = try #require(faces("digits, days left").first)
        #expect(days.choices.slots.values.contains("days"))
        for face in faces("daylight left") {
            #expect(face.choices.slots.values.contains("light") && face.choices.isBlack == face.design.isBlack)
        }
    }

    @Test func whatIsNotWantedStandsNowhere() throws {
        let faces = faces("no heart rate or steps and stress, black")
        #expect(!faces.isEmpty)
        for face in faces {
            #expect(face.choices.isBlack == true)
            #expect(Set(face.choices.slots.values).isDisjoint(with: ["pulse", "steps", "stress"]), "\(face.id)")
        }
        #expect(self.faces("not black").allSatisfy { $0.choices.isBlack == false })
    }

    @Test func aSimpleOneIsEmptyWhereItCanBe() throws {
        let digits = try #require(faces("simple, steps").first { $0.id == "digits" })
        #expect(digits.choices.slots == ["window": "steps", "block": "none"])
    }

    @Test func whatHasNoPlaceIsNamed() throws {
        let deco = try #require(faces("art deco, heart rate, steps, moon, stress, calories").first)
        #expect(deco.id == "deco" && deco.missing.count == 2)
        #expect(Set(deco.choices.slots.values).count == 3, "each value stands once")
        #expect(faces("deco, garage door, living room").first?.missing.count == 1)
    }

    @Test func theHomeAndACity() throws {
        let door = try #require(faces("Dial with the garage door").first)
        #expect(door.id == "dial" && door.choices.slots.values.contains("home:g"))
        let world = try #require(faces("world map, time in Tokyo").first)
        #expect(world.id == "world" && world.city?.zone == "Asia/Tokyo")
        #expect(world.choices.slots.values.contains("zone"))
        #expect(faces("São Paulo").first?.city?.zone == "America/Sao_Paulo")
    }

    @Test func whatThePhoneCannotGiveIsOnlyThereWhenAskedFor() {
        #expect(faces("classic", missing: ["event"]).allSatisfy { !$0.choices.slots.values.contains("event") })
        #expect(faces("next meeting", missing: ["event"]).allSatisfy { $0.choices.slots.values.contains("event") })
    }

    @Test(arguments: ["", " ", "a cat", "something nice for my watch", "the", "Mou", "|||", "🦷"])
    func otherWordsSayNothing(words: String) { #expect(faces(words).isEmpty) }

    @Test func everyAnswerIsAFaceTheWatchCanDraw() throws {
        for words in ["white", "only the date", "outdoor, wind, rain, pressure, climb, elevation", "analog, moon, no date",
                      "big, seconds", "elegant dinner", "time zone and messages, alarms",
                      String(repeating: "steps, moon and ", count: 200)] {
            let faces = faces(words)
            #expect((1...4).contains(faces.count), "\(words)")
            for face in faces {
                for slot in face.design.slots {
                    #expect(slot.values.contains(face.choices.slots[slot.id] ?? ""), "\(words) \(face.id)")
                }
                #expect((try? face.design.payload(face.choices.numbered(face.design).choices)) != nil)
            }
        }
    }

    @Test func aFaceFoundIsKept() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = FaceShelf(folder: folder, builtIn: builtIn)
        let face = try #require(shelf.faces(for: "world map, time in Tokyo, steps, white").first)
        #expect(shelf.choices(for: face.design) != face.choices, "looking changes nothing")
        shelf.take(face)
        let later = FaceShelf(folder: folder, builtIn: builtIn)
        #expect(later.choices(for: face.design) == face.choices)
        #expect(later.city.name == "Tokyo")
    }
}
