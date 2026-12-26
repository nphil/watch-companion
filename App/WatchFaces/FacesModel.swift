import AppCore
import AppSources
import Diagnostics
import Faces
import Foundation
import Observation
import ScreenData

/// The watch faces as the screens show them. Choosing, writing and answering the watch is `FaceShelf`'s, for the real watch
/// and the made-up one alike.
@MainActor
@Observable
final class FacesModel {
    /// Where one face stands, for its button.
    enum Step: Equatable {
        case ask
        /// The watch's half is on its way.
        case moving(Double)
        case waitingForWatch
        /// The face itself is.
        case sending(Double)
        /// The watch has it, and draws it when someone looks.
        case raise
        /// It goes over once the watch is there.
        case away
        /// It goes over when the watch asks, at this time at the latest.
        case soon(Date)
        /// The watch never asked: its owner has to pick the app's watch face there, once.
        case choose
        case onWatch
        /// The watch got it several times and still shows another.
        case refused
        /// The watch gave it up: drawing it takes too long there.
        case tooSlow
        case failed(AppFailure)
    }

    /// How the radio reaches the app's watch face on the watch.
    struct Way {
        var hands: any FaceHands
        /// Its ID. Nil: it is not on the watch.
        var app: @MainActor () -> String?
        /// What only the phone knows.
        var values: @Sendable () async -> FaceValues
    }

    /// The watch asks this often at least. After two times without a word it shows another watch face.
    nonisolated static let rhythm: TimeInterval = 5 * 60
    private static let silence = 2 * rhythm + 60
    private static let listAge: TimeInterval = 6 * 3600

    private(set) var designs: [FaceDesign] = []
    private(set) var status: FaceStatus
    /// Goes up with every choice: the cue to draw again.
    private(set) var edition = 0
    /// Goes up when the painter got new readings.
    private(set) var dataEdition = 0
    private(set) var data = FaceData()
    /// The marked values of the home, in the order chosen there. Nil while there is no answer from it.
    private(set) var home: [FaceHome]?
    /// It was asked and did not answer.
    private(set) var isHomeSilent = false
    private(set) var is12Hour = true
    @ObservationIgnored let painter = FacePainter()

    @ObservationIgnored let shelf: FaceShelf
    @ObservationIgnored private let web: any Web
    @ObservationIgnored private let note: (String, LogLevel) -> Void
    /// Since when the watch is there. Nil while it is away.
    private var connected: Date?
    @ObservationIgnored private var way: Way?
    /// How far a face is that goes over without being asked for. Nil: none does.
    private var share: Double?
    /// The watch keeps the chosen face and did not say yet that it shows it.
    private var isKept = false
    @ObservationIgnored private var handing: Task<Void, Never>?
    /// The face that was handed over last, whatever came of it.
    @ObservationIgnored private var handed: String?
    /// The watch did not take that one. A watch face that asked since then runs, and may take it now.
    @ObservationIgnored private var isRefused = false
    @ObservationIgnored private var loaded: (address: URL, at: Date)?

    init(shelf: FaceShelf, web: any Web, note: @escaping (String, LogLevel) -> Void) {
        (self.shelf, self.web, self.note) = (shelf, web, note)
        status = shelf.status
        let events = shelf.events()
        take()
        Task { [weak self] in
            for await _ in events { self?.take() }
        }
    }

    private func take() {
        let (designs, status) = (shelf.designs, shelf.status)
        if designs != self.designs { self.designs = designs }
        if isRefused, status.asked != self.status.asked { handed = nil }
        if status != self.status {
            if status.stage != self.status.stage {
                note("Faces: \(status.stage)", [.refused, .tooSlow].contains(status.stage) ? .problem : .normal)
            }
            if let trouble = status.trouble, trouble != self.status.trouble { note("Faces: \(trouble)", .problem) }
            if let pulse = status.pulse, pulse != self.status.pulse { note("Faces: the heart rate shown is \(pulse)", .normal) }
            self.status = status
        }
        handOver()
    }

    // MARK: To the watch, without waiting to be asked

    func reach(by way: Way) {
        self.way = way
        handOver()
    }

    /// Gives the chosen face to the watch, once: where that does not work, the watch gets it when it asks.
    func handOver() {
        guard status.stage == .waiting, connected != nil, let way, let app = way.app(), let name = shelf.parcel()?.name else {
            if status.stage != .waiting { (isKept, handed) = (false, nil) }
            return
        }
        guard name != handed else { return }
        handing?.cancel()
        (handed, isRefused, isKept, share) = (name, false, false, 0.05)
        handing = Task { [shelf] in
            // Several touches in a row make one.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let values = await way.values(), start = Date.now
            let end = await shelf.handOver(to: way.hands, app: app, values: values, said: { [weak self] words in
                await self?.said(name, words)
            }, moved: { [weak self] share in await self?.moved(name, share) })
            guard !Task.isCancelled else { return }
            (share, isKept, isRefused) = (nil, end == .kept, end == .refused)
            let seconds = Date.now.timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))
            note("Faces: \(name) handed over, \(end.map { "\($0)" } ?? "nothing to do") after \(seconds) s",
                 end == .refused ? .problem : .normal)
            take()
        }
    }

    private func said(_ name: String, _ words: String) { note("Faces: \(name), \(words)", .normal) }

    private func moved(_ name: String, _ share: Double) {
        if name == handed, self.share != nil { self.share = share }
    }

    var isSending: Bool { share != nil }

    /// Until the face that goes over now is there, or stays behind.
    func settle() async { await handing?.value }

    /// Finds out when the watch shows what it was handed, for as long as someone looks at the face's page. It takes that
    /// when its owner looks at it or picks the app's watch face, and says so only when asked.
    func watchFace() async {
        while !Task.isCancelled {
            if isKept, status.stage == .waiting, connected != nil, let way, let app = way.app() {
                await shelf.look(by: way.hands, app: app)
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// The designs the app came with.
    static var builtIn: Data {
        Bundle.main.url(forResource: "list", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()
    }

    // MARK: Reading

    /// The groups in the order of the list, each with its designs.
    var groups: [(name: String, designs: [FaceDesign])] {
        var names: [String] = []
        for design in designs where !names.contains(design.group) { names.append(design.group) }
        return names.map { name in (name, designs.filter { $0.group == name }) }
    }

    func design(_ id: String?) -> FaceDesign? { designs.first { $0.id == id } }

    /// The face the watch shows, nil when that is not known: the app's watch face may be gone from it.
    func shown(_ app: ListedApp?) -> FaceDesign? {
        if let app, app.onWatch == nil { return nil }
        return design(status.shown)
    }

    func choices(for design: FaceDesign) -> FaceChoices {
        _ = edition
        return shelf.choices(for: design)
    }

    var city: FaceCity {
        _ = edition
        return shelf.city
    }

    /// What a choice is called: a value of the watch by its own name, one of the home by Home Assistant's.
    func title(_ word: String) -> String {
        guard let id = FaceValue.homeID(word) else { return FaceValue.title(word) ?? "" }
        return home?.first { $0.id == id }?.name ?? "--"
    }

    /// `wished`: as somebody's words would have it, not as it is.
    func order(_ design: FaceDesign, wished: WishedFace? = nil, minute: Double) -> FaceOrder {
        let (choices, ids) = (wished?.choices ?? choices(for: design)).numbered(design)
        return FaceOrder(design: design, choices: choices, is12Hour: is12Hour, minute: Int(minute.rounded(.down)),
                         data: dataEdition, home: (home ?? []).placed(ids).map { $0.map(FaceData.Home.init) },
                         zone: wished?.city.map(FaceData.Zone.init))
    }

    /// `app` is the watch's half, as the page Apps lists it; nil when only the watch tells of it.
    func step(of id: String, app: ListedApp?, now: Date) -> Step {
        guard status.chosen == id else { return .ask }
        switch app?.button {
        case .moving(let share): return .moving(share)
        case .waiting: return .waitingForWatch
        case .get: return .ask
        case .failed(let failure) where app?.onWatch == nil: return .failed(failure)
        default: break
        }
        switch status.stage {
        case .none: return .ask
        case .onWatch: return .onWatch
        case .refused: return .refused
        case .tooSlow: return .tooSlow
        case .waiting: break
        }
        guard let connected else { return .away }
        if let share { return .sending(share) }
        guard let asked = status.asked else { return .choose }
        if isKept { return now.timeIntervalSince(asked) > Self.rhythm + 60 ? .choose : .raise }
        let isSilent = min(now.timeIntervalSince(asked), now.timeIntervalSince(connected)) > Self.silence
        return isSilent ? .choose : .soon(asked + Self.rhythm)
    }

    // MARK: What the screens do

    func use(_ id: String) {
        note("Faces: \(id) chosen", .normal)
        change { $0.use(id) }
    }

    func stop() { change { $0.use(nil) } }

    /// The watch's half goes on the watch anew: what an earlier one said counts no more.
    func startsOver() { change { $0.forgetWatch() } }

    func set(_ word: String, in slot: String, of design: String) { change { $0.set(word, in: slot, of: design) } }
    func set(isBlack: Bool, of design: String) { change { $0.set(isBlack: isBlack, of: design) } }

    /// The faces for somebody's own words.
    func faces(for words: String) -> [WishedFace] {
        _ = edition
        return shelf.faces(for: words, home: home ?? [])
    }

    func take(_ face: WishedFace) {
        note("Faces: \(face.id) filled in from words", .normal)
        change { $0.take(face) }
        if let city = face.city { set(city: city) }
    }

    func set(city: FaceCity) {
        change { $0.set(city: city) }
        var data = data
        data.zone = FaceData.Zone(city)
        take(data)
    }

    private func change(_ body: (FaceShelf) -> Void) {
        body(shelf)
        edition += 1
        take()
    }

    /// How the iPhone writes times, and whether it can name the next event.
    func follow(is12Hour: Bool, hasCalendar: Bool) {
        self.is12Hour = is12Hour
        change { $0.set(is12Hour: is12Hour, missing: hasCalendar ? [] : ["event"]) }
    }

    /// What Home Assistant said, nil when it did not answer.
    func take(home values: [FaceHome]?) {
        if values != home { home = values }
        if isHomeSilent != (values == nil) { isHomeSilent = values == nil }
    }

    func take(_ data: FaceData) {
        var data = data
        data.zone = data.zone ?? FaceData.Zone(shelf.city)
        guard dataEdition == 0 || data != self.data else { return }
        self.data = data
        Task {
            await painter.take(data)
            dataEdition += 1
        }
    }

    /// The source's designs, unless they were read a short while ago.
    func load(_ address: URL?) async {
        guard let address, loaded?.address != address || loaded.map({ Date.now.timeIntervalSince($0.at) > Self.listAge }) == true
        else { return }
        loaded = (address, .now)
        do {
            try await shelf.load(from: address, over: web)
        } catch {
            loaded = nil
            note("Faces: designs not read", .problem)
        }
        take()
    }

    func watch(isThere: Bool) {
        if isThere {
            connected = connected ?? .now
            handOver()
        } else {
            handing?.cancel()
            (connected, share, handed) = (nil, nil, nil)
        }
    }
}
