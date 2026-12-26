import AppSources
import Foundation
import Synchronization
import WatchLink

/// The second city of a face that shows one.
public struct FaceCity: Codable, Hashable, Sendable {
    public var name: String
    /// Its time zone, by the name systems use: `Europe/London`.
    public var zone: String

    public init(name: String, zone: String) { (self.name, self.zone) = (name, zone) }

    /// Minutes from UTC now: a city changes its clocks too.
    public var offset: Int { (TimeZone(identifier: zone)?.secondsFromGMT() ?? 0) / 60 }

    /// The system's cities by name, without its technical zones.
    public static let all: [FaceCity] = TimeZone.knownTimeZoneIdentifiers.compactMap { zone in
        guard zone.contains("/"), let last = zone.split(separator: "/").last else { return nil }
        return FaceCity(name: last.replacingOccurrences(of: "_", with: " "), zone: zone)
    }
    .sorted { $0.name < $1.name }

    /// Until one is chosen: far away from most people who are not in one of the two.
    static var usual: FaceCity {
        let london = FaceCity(name: "London", zone: "Europe/London")
        return london.offset * 60 == TimeZone.current.secondsFromGMT() ? FaceCity(name: "Tokyo", zone: "Asia/Tokyo") : london
    }
}

/// The chosen face, on its way or there.
public struct FaceStatus: Equatable, Sendable {
    public enum Stage: Sendable {
        case none
        /// The watch gets it when it next asks.
        case waiting
        case onWatch
        /// The watch got it several times and still shows another.
        case refused
        /// Drawing it would have held the watch up: it shows the plain time instead.
        case tooSlow
    }

    public var stage = Stage.none
    /// The design the person wants on the watch.
    public var chosen: String?
    /// The design the watch said it shows.
    public var shown: String?
    /// When the watch last asked, or said what it shows. Nil: it never did, so its owner has not picked the app's watch
    /// face there yet.
    public var asked: Date?
    /// What the watch said about drawing the face it has, for the journal: "deco.3 took 1240 ms". Nil when all is well.
    public var trouble: String?
    /// How far the heart rate it shows was from its sensor's, for the journal. Only when it has just measured that.
    public var pulse: String?
}

/// The heart rate that faces show against the one the watch's sensor had in the same second (`FORMAT.md` in the notes
/// repository, "The pulse"): `pulse=60+6+25+10` are the looks, how many were apart, all gaps together and the widest.
struct FacePulse: Codable, Equatable {
    var looks, apart, sum, widest: Int

    init?(_ asked: [String: String]) {
        let numbers = (asked["pulse"] ?? "").split(separator: "+").map { Int($0) ?? -1 }
        guard numbers.count == 4, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        (looks, apart, sum, widest) = (numbers[0], numbers[1], numbers[2], numbers[3])
    }

    var words: String {
        guard apart > 0 else { return "the sensor's in all \(looks) looks" }
        let mean = (Double(sum) / Double(apart) * 10).rounded() / 10
        return "apart from the sensor's in \(apart) of \(looks) looks, by \(mean) on average, \(widest) at most"
    }
}

/// What the watch says about a face it could not draw as it is (`FORMAT.md` in the notes repository, "A design that
/// holds the watch"): `slow=deco.3+1240`, or `bad=deco.3` when it was restarted in the middle of the first drawing.
struct FaceFuse: Codable, Equatable {
    var face: String
    /// Nil: the drawing never ended.
    var milliseconds: Int?

    init?(_ asked: [String: String]) {
        if let bad = asked["bad"] {
            face = bad
        } else if let parts = asked["slow"]?.split(separator: "+"), parts.count == 2, let took = Int(parts[1]) {
            (face, milliseconds) = (String(parts[0]), took)
        } else {
            return nil
        }
    }

    /// The watch shows the plain time instead. Up to a second it only draws nothing of the face each second.
    var isBlown: Bool { (milliseconds ?? .max) > 1000 }
    var words: String { "\(face) \(milliseconds.map { "took \($0) ms" } ?? "never finished")" }
}

/// The chosen face on its way to a watch that did not ask for it.
public struct FaceParcel: Equatable, Sendable {
    /// As the watch will call it: the design's ID, a dot, and the number the phone wrote into it.
    public var name: String
    /// The answer it would get if it asked.
    public var text: String
}

/// All designs, what was chosen for each, and the one for the watch. The watch asks every five minutes and gets what is
/// new; `parcel` is for the way that does not wait for it.
public final class FaceShelf: Sendable {
    /// The app asks to answer requests to this host (`LinkOptions.webHosts`).
    public static let host = "face.invalid"
    /// How often the watch gets the same face before it counts as refused.
    private static let tries = 3

    private struct Report: Codable {
        /// As the watch said it: the design's ID, a dot, and the number the phone wrote into it. Empty: the plain time.
        var face: String, build: Int, at: Date
        var fuse: FaceFuse?
        var pulse: FacePulse?
        /// Its last try to read the watch's records never ended, so rings and graphs only know the newest half hour.
        var lacksDay: Bool?
        /// When it said so without asking for anything.
        var seen: Date?
        /// The design that is really to be seen there.
        var design: String? { face.isEmpty || fuse?.isBlown == true ? nil : String(face.prefix { $0 != "." }) }
        var trouble: String? { fuse?.words ?? (lacksDay == true ? "the watch's records cannot be read" : nil) }
    }

    /// A face as it was written for the watch, and the number that tells it from the ones before.
    private struct Written: Codable, Equatable {
        var design: String, payload: Data, number: UInt8
        var name: String { "\(design).\(number)" }
    }

    private struct Memory: Codable {
        var chosen: String?
        var choices: [String: FaceChoices] = [:]
        var city: FaceCity?
        var showsCity = false
        /// The IDs behind `home1`, `home2` … of the chosen face, as it was last written.
        var home: [String]?
        var wanted: Written?
        /// What the watch said it shows, while that is known byte by byte.
        var there: Written?
        var last: UInt8 = 1
        var sent = 0
        var isRefused = false
        /// Refused because drawing it takes the watch too long.
        var isTooSlow: Bool?
        /// The watch holds values from here, which have to go when there are none any more.
        var hasValues = false
        var report: Report?
    }

    private struct State {
        var memory = Memory()
        var designs: [FaceDesign]
        var is12Hour = true
        /// Values the phone cannot give now: a slot's own choice passes over them.
        var missing: Set<String> = []
        var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    }

    private let folder: URL
    private let state: Mutex<State>

    /// `builtIn` is the list the app came with, for the time before a source's was read.
    public init(folder: URL, builtIn: Data) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = (try? Data(contentsOf: Self.list(in: folder))).flatMap(FaceDesign.list)?.designs ?? []
        var state = State(designs: kept.isEmpty ? FaceDesign.list(builtIn)?.designs ?? [] : kept)
        if let data = try? Data(contentsOf: Self.memory(in: folder)),
           let memory = try? JSONDecoder().decode(Memory.self, from: data) { state.memory = memory }
        self.state = Mutex(state)
    }

    private static func list(in folder: URL) -> URL { folder.appending(path: "list.json") }
    private static func memory(in folder: URL) -> URL { folder.appending(path: "chosen.json") }

    // MARK: Designs

    /// The ones the watch can draw: a design made for a later build of its half waits until that is installed.
    public var designs: [FaceDesign] {
        state.withLock { state in
            let build = state.memory.report?.build ?? .max
            return state.designs.filter { $0.needs <= build }
        }
    }

    /// Reads a source's list (`OfferedApp.faces`). It takes the place of the one before.
    public func load(from address: URL, over web: any Web) async throws {
        guard let data = try? await web.content(of: address) else { throw SourceError.unreachable }
        guard let list = FaceDesign.list(data) else { throw SourceError.notASource }
        guard list.format == 1 else { throw SourceError.tooNew }
        guard !list.designs.isEmpty else { throw SourceError.notASource }
        guard state.withLock({ $0.designs != list.designs }) else { return }
        try? data.write(to: Self.list(in: folder), options: .atomic)
        change { $0.designs = list.designs }
    }

    // MARK: Choices

    /// What a slot can show here: nothing this app has no name for.
    public static func values(of slot: FaceDesign.Slot) -> [String] { slot.values.filter { FaceValue.title($0) != nil } }

    /// A choice for every slot, the person's or the best the phone can give.
    public func choices(for design: FaceDesign) -> FaceChoices { state.withLock { Self.choices(for: design, $0) } }

    private static func choices(for design: FaceDesign, _ state: State) -> FaceChoices {
        let own = state.memory.choices[design.id] ?? FaceChoices()
        var result = FaceChoices(isBlack: own.isBlack ?? design.isBlack)
        for slot in design.slots {
            let values = values(of: slot)
            let word = own.slots[slot.id].flatMap { values.contains($0) || slot.takesHome && FaceValue.homeID($0) != nil ? $0 : nil }
                ?? values.first { !state.missing.contains($0) } ?? values.first
            if let word { result.slots[slot.id] = word }
        }
        return result
    }

    public func set(_ word: String, in slot: String, of design: String) {
        change { $0.memory.choices[design, default: FaceChoices()].slots[slot] = word }
    }

    public func set(isBlack: Bool, of design: String) {
        change { $0.memory.choices[design, default: FaceChoices()].isBlack = isBlack }
    }

    /// The faces that fit somebody's own words best, at most four. Empty when nothing in them says anything about a face.
    public func faces(for words: String, home: [FaceHome] = []) -> [WishedFace] {
        let designs = designs
        return FaceWish(words, designs: designs, home: home).faces(of: designs, missing: state.withLock { $0.missing })
    }

    /// Fills the design in as it was found.
    public func take(_ face: WishedFace) {
        change { state in
            state.memory.choices[face.id] = face.choices
            if let city = face.city { state.memory.city = city }
        }
    }

    public var city: FaceCity { state.withLock { $0.memory.city ?? .usual } }
    public func set(city: FaceCity) { change { $0.memory.city = city } }

    /// How the iPhone shows times, and the value words it has nothing for now.
    public func set(is12Hour: Bool, missing: Set<String>) {
        guard state.withLock({ $0.is12Hour != is12Hour || $0.missing != missing }) else { return }
        change { ($0.is12Hour, $0.missing) = (is12Hour, missing) }
    }

    // MARK: The face for the watch

    /// The chosen face shows values of the home: the answer to the watch should carry them.
    public var holdsHome: Bool { state.withLock { $0.memory.chosen != nil && $0.memory.home?.isEmpty == false } }

    /// The chosen face shows this value.
    public func holds(_ word: String) -> Bool {
        state.withLock { state in
            guard let design = state.designs.first(where: { $0.id == state.memory.chosen }) else { return false }
            return Self.choices(for: design, state).slots.values.contains(word)
        }
    }

    public var status: FaceStatus {
        state.withLock { state in
            let memory = state.memory
            let report = memory.report
            var status = FaceStatus(chosen: memory.chosen, shown: report?.design, asked: report.map { max($0.at, $0.seen ?? $0.at) },
                                    trouble: report?.trouble, pulse: report?.pulse?.words)
            guard let wanted = memory.wanted, memory.chosen != nil else { return status }
            let refused: FaceStatus.Stage = memory.isTooSlow == true ? .tooSlow : .refused
            status.stage = memory.there == wanted ? .onWatch : memory.isRefused ? refused : .waiting
            return status
        }
    }

    /// This one for the watch, or none. Again for the chosen one: tries again when it was refused.
    public func use(_ design: String?) {
        change { state in
            state.memory.chosen = design
            // The watch keeps away from the number of one that was too slow: the same face needs a new one.
            if design == nil || state.memory.isTooSlow == true { state.memory.wanted = nil }
            (state.memory.sent, state.memory.isRefused, state.memory.isTooSlow) = (0, false, nil)
        }
    }

    /// The watch's half was deleted or is another watch's: what it said counts no more.
    public func forgetWatch() {
        change { state in
            (state.memory.report, state.memory.there) = (nil, nil)
            (state.memory.sent, state.memory.isRefused, state.memory.isTooSlow) = (0, false, nil)
        }
    }

    /// Yields whenever something here changed.
    public func events() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in self?.state.withLock { $0.listeners[id] = nil } }
        state.withLock { $0.listeners[id] = continuation }
        return stream
    }

    private func change(_ body: (inout State) -> Void) {
        let listeners = state.withLock { state in
            body(&state)
            Self.write(&state)
            keep(state.memory)
            return Array(state.listeners.values)
        }
        for listener in listeners { listener.yield() }
    }

    /// The chosen face as bytes, with a new number when they are not what they were.
    private static func write(_ state: inout State) {
        guard let id = state.memory.chosen, let design = state.designs.first(where: { $0.id == id }) else { return }
        let (choices, home) = choices(for: design, state).numbered(design)
        state.memory.showsCity = choices.slots.values.contains("zone")
        state.memory.home = home
        guard let payload = try? Data(design.payload(choices, is12Hour: state.is12Hour)),
              state.memory.wanted?.payload != payload else { return }
        if let there = state.memory.there, there.payload == payload {
            state.memory.wanted = there
        } else {
            state.memory.wanted = Written(design: id, payload: payload, number: next(&state.memory))
        }
        (state.memory.sent, state.memory.isRefused, state.memory.isTooSlow) = (0, false, nil)
    }

    /// 2 to 255: the design the watch came with has 1. Never the number of what it shows now.
    private static func next(_ memory: inout Memory) -> UInt8 {
        let used = memory.report.flatMap { UInt8($0.face.split(separator: ".").last ?? "") }
        repeat { memory.last = memory.last == 255 ? 2 : memory.last + 1 } while memory.last == used
        return memory.last
    }

    private func keep(_ memory: Memory) {
        guard let data = try? JSONEncoder().encode(memory) else { return }
        try? data.write(to: Self.memory(in: folder), options: [.atomic])
    }

    // MARK: The watch

    /// Answers `https://face.invalid/1/now?face=<id>.<number>&build=<n>`: the chosen face if the watch shows another, and
    /// what only the phone knows. 404 when there is nothing to say. Takes milliseconds and no network: ask for the values
    /// of the home before, where `holdsHome`.
    public func answer(_ request: WebRequest, values: FaceValues = FaceValues(), now: Date = .now) -> WebAnswer {
        guard let parts = URLComponents(string: request.address), parts.host?.lowercased() == Self.host,
              parts.path == "/1/now" else { return .status(404) }
        let asked = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        let report = Report(face: asked["face"] ?? "", build: asked["build"].flatMap(Int.init) ?? 1, at: now,
                            fuse: FaceFuse(asked), pulse: FacePulse(asked), lacksDay: asked["day"] == "bad")
        var bytes: [UInt8]?
        change { state in
            state.memory.report = report
            let face = Self.face(for: report, &state.memory)
            let told = Self.tell(values, &state.memory)
            guard face != nil || told != nil else { return }
            bytes = FaceAnswer.bytes(design: face, values: told)
        }
        return bytes.map { .text(Data($0).base64EncodedString()) } ?? .status(404)
    }

    /// The chosen face for a watch that did not ask, nil when it is there already, was refused, or cannot be drawn there.
    public func parcel(values: FaceValues = FaceValues()) -> FaceParcel? {
        state.withLock { state in
            let memory = state.memory
            guard memory.chosen != nil, let wanted = memory.wanted, memory.there != wanted, !memory.isRefused,
                  Int(wanted.payload.first ?? 0) <= memory.report?.build ?? .max else { return nil }
            var copy = memory
            let bytes = FaceAnswer.bytes(design: Self.numbered(wanted), values: Self.tell(values, &copy))
            return FaceParcel(name: wanted.name, text: Data(bytes).base64EncodedString())
        }
    }

    /// The watch keeps this one now. Should it ask before it said so, the face is not taken for one of somebody else's.
    public func gave(_ parcel: FaceParcel) {
        change { if $0.memory.wanted?.name == parcel.name { $0.memory.sent = max(1, $0.memory.sent) } }
    }

    /// The watch said what it shows, without asking for anything.
    public func shows(_ name: String, now: Date = .now) {
        change { state in
            var report = state.memory.report ?? Report(face: name, build: 1, at: now)
            (report.face, report.fuse, report.pulse, report.seen) = (name, nil, nil, now)
            state.memory.report = report
            if let wanted = state.memory.wanted, wanted.name == name {
                (state.memory.there, state.memory.isRefused) = (wanted, false)
            } else if state.memory.there?.name != name {
                state.memory.there = nil
            }
        }
    }

    /// What only the phone knows, as bytes. Nil when there is nothing, and nothing from before to take back.
    private static func tell(_ values: FaceValues, _ memory: inout Memory) -> [UInt8]? {
        var values = values
        if memory.showsCity { values.city = memory.city ?? .usual }
        let told = try? values.payload(home: memory.home ?? [])
        let hasValues = told?.first.map { $0 > 0 } ?? false
        let isTelling = hasValues || memory.hasValues
        memory.hasValues = hasValues
        return isTelling ? told : nil
    }

    private static func numbered(_ face: Written) -> [UInt8] {
        var payload = [UInt8](face.payload)
        payload[1] = face.number
        return payload
    }

    /// The bytes to send, nil when the watch shows the face, cannot draw it, or did not take it.
    private static func face(for report: Report, _ memory: inout Memory) -> [UInt8]? {
        guard var wanted = memory.wanted else { return nil }
        if let fuse = report.fuse, fuse.isBlown, fuse.face == wanted.name {
            (memory.there, memory.isRefused, memory.isTooSlow) = (nil, true, true)
            return nil
        }
        if report.face == wanted.name {
            guard memory.sent == 0, memory.there != wanted else {
                (memory.there, memory.isRefused) = (wanted, false)
                return nil
            }
            // Never sent, so it is one an earlier life of this app wrote with the same number.
            wanted.number = next(&memory)
            memory.wanted = wanted
        }
        if memory.there?.name != report.face { memory.there = nil }
        guard Int(wanted.payload.first ?? 0) <= report.build else { return nil }
        guard memory.sent < tries else {
            memory.isRefused = true
            return nil
        }
        memory.sent += 1
        return numbered(wanted)
    }
}
