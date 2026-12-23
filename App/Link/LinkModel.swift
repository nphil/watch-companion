import AppCore
import Foundation
import Observation
import UIKit
import WatchLink
import WatchStore

/// The watch as the screens see it.
@MainActor
@Observable
final class LinkModel {
    static let shared = LinkModel()

    /// Looking for a first watch.
    enum Search: Equatable, Sendable {
        case idle, running, bluetoothOff, notAllowed
    }

    /// Ends when a watch is found: then there is a `watchID`.
    private(set) var search = Search.idle
    private(set) var phase = LinkKeeper.Phase.idle
    private(set) var watchID: UUID?
    /// The brand of the chosen watch; before one is chosen, the one on offer.
    private(set) var kind: WatchKind
    /// The watch's name, also while it is away.
    private(set) var name: String?
    /// The level last read, also while the watch is away.
    private(set) var battery: Int?
    /// The version of the watch's software.
    private(set) var software: String?
    private(set) var sharesNotifications: Bool?
    /// Files fetched and files wanted in the sync under way.
    private(set) var fetching: (done: Int, of: Int)?
    /// Questions answered and known of the interview under way.
    private(set) var interviewed: (done: Int, of: Int)?
    /// The raw answers of the last interview, to be shared with the report.
    private(set) var interviewFile = InterviewFile.last
    /// When the watch was last read completely.
    private(set) var lastSync: Date?
    /// Until when the watch rings, after `ringWatch`.
    private(set) var ringingUntil: Date?
    /// Goes up whenever stored data changed: the cue to `read` again.
    private(set) var dataVersion = 0
    let journal = Journal()
    let trial = Trial()

    /// Test switch: how the app answers when the watch asks to get notifications through it.
    var offersNotifications: Bool {
        didSet {
            UserDefaults.standard.set(offersNotifications, forKey: Key.offersNotifications)
            startRadio()
            radio.restart()
        }
    }

    @ObservationIgnored private let radio: WatchRadio
    @ObservationIgnored private var isFirstPairing = false
    @ObservationIgnored private var answers: InterviewFile?
    @ObservationIgnored private let stores: Stores
    @ObservationIgnored private var store: WatchStore?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var changes: Task<Void, Never>?

    private static let ringSeconds = 30

    private enum Key {
        static let watch = "watch"
        static let kind = "watchKind"
        static let offersNotifications = "offersNotifications"
        static let serial = "watchSerial"
    }

    private init() {
        watchID = UserDefaults.standard.string(forKey: Key.watch).flatMap(UUID.init)
        let saved = UserDefaults.standard.string(forKey: Key.kind)
        let kind = WatchKind.all.first { $0.id == saved } ?? WatchKind.all[0]
        self.kind = kind
        offersNotifications = UserDefaults.standard.bool(forKey: Key.offersNotifications)
        let (reports, inbox) = AsyncStream.makeStream(of: WatchRadio.Report.self)
        let phone = Phone(name: UIDevice.current.name, maker: "Apple", model: UIDevice.current.model,
                          locale: Locale.current.identifier(.icu).split(separator: "@").first.map(String.init) ?? "en_US")
        let stores = Stores(in: .applicationSupportDirectory.appending(path: "watches", directoryHint: .isDirectory))
        self.stores = stores
        radio = WatchRadio(phone: phone, kind: kind, stores: stores) { inbox.yield($0) }
        Task { for await report in reports { self.receive(report) } }
    }

    /// Runs at every launch, also when iOS starts the app in the background to hand it the watch.
    func launch() {
        let isBackground = UIApplication.shared.applicationState == .background
        journal.note("--- Launched\(isBackground ? " in the background" : "")")
        trial.launched()
        Awakening.arrange()
        openRemembered()
        if watchID != nil { startRadio() }
    }

    // MARK: What the screens ask for

    /// Looks for a watch and connects to the first one found. The first time iOS asks for Bluetooth, and with a watch
    /// that is not paired yet for the code on its screen.
    func connect() {
        guard watchID == nil else { return }
        journal.note("Looking for a watch")
        search = .running
        radio.search(for: WatchKind.all)
    }

    func stopSearching() {
        search = .idle
        radio.stopSearch()
    }

    /// Lets go of the watch and forgets it. Its data stays here, and iOS stays paired with it.
    func removeWatch() {
        journal.note("Watch removed")
        radio.stop()
        (watchID, name, battery, software, sharesNotifications) = (nil, nil, nil, nil, nil)
        (store, lastSync, ringingUntil, fetching, interviewed) = (nil, nil, nil, nil, nil)
        answers = nil
        changes?.cancel()
        dataVersion += 1
        UserDefaults.standard.removeObject(forKey: Key.watch)
        UserDefaults.standard.removeObject(forKey: Key.serial)
    }

    func readBattery() { radio.readBattery() }
    func reconnect() { radio.restart() }
    func askToShareNotifications() { radio.askToShareNotifications() }

    /// Makes the watch ring or vibrate for a while. False when no watch did.
    @discardableResult
    func ringWatch() async -> Bool {
        let isRinging = await radio.findWatch(seconds: Self.ringSeconds)
        journal.note("Ring the watch: \(isRinging ? "ringing" : "no watch answered")")
        return isRinging
    }

    func stopRinging() { radio.stopFinding() }

    /// Asks the watch about its apps and settings, which changes nothing on it; a running sync goes first.
    /// `interviewed` shows how far it is, `interviewFile` holds the answers. False when no watch is connected.
    @discardableResult
    func interview() async -> Bool { await radio.interview() }

    /// Starts a sync. False when no watch is connected.
    @discardableResult
    func syncNow() async -> Bool { await radio.syncNow() }

    /// Reads from the watch's data, off the main thread. Nil while there is none or when reading fails.
    func read<Value: Sendable>(_ read: @escaping @Sendable (WatchStore) throws -> Value) async -> Value? {
        guard let store else { return nil }
        return await Task.detached(priority: .userInitiated) { try? read(store) }.value
    }

    /// What Home Assistant is sent from. Waits for the data to be opened.
    func homeSource() async -> HomeService.Source? {
        await opening?.value
        return store.map { HomeService.Source(store: $0, isConnected: phase == .ready) }
    }

    // MARK: The watch's data

    /// The data of the watch met last, so that it is there before the watch is, also in the background.
    private func openRemembered() {
        guard watchID != nil, let serial = UserDefaults.standard.string(forKey: Key.serial) else { return }
        let (stores, reader) = (stores, kind.reader)
        opening = Task {
            let found = await Task.detached { () -> (WatchStore, KnownWatch?)? in
                guard let store = try? stores.store(serial: serial, reader: reader) else { return nil }
                return (store, store.knownWatch)
            }.value
            if let found, watchID != nil, store == nil { adopt(found.0, found.1) }
        }
    }

    private func adopt(_ store: WatchStore, _ known: KnownWatch?) {
        name = name ?? known?.device.name
        battery = battery ?? known?.device.battery?.percent
        software = software ?? known?.device.firmware
        lastSync = known?.synced ?? lastSync
        guard store !== self.store else { return }
        self.store = store
        dataVersion += 1
        changes?.cancel()
        let updates = store.updates()
        changes = Task { for await _ in updates { dataVersion += 1 } }
    }

    // MARK: What happened

    private func startRadio() {
        guard let watchID else { return }
        var options = LinkOptions()
        options.isFirstPairing = isFirstPairing
        options.sendsNotifications = offersNotifications
        options.isTracing = true
        radio.start(watch: watchID, as: kind, options)
    }

    private func use(_ watch: UUID, _ kind: WatchKind, isFirstPairing: Bool) {
        self.isFirstPairing = isFirstPairing
        self.kind = kind
        watchID = watch
        search = .idle
        UserDefaults.standard.set(watch.uuidString, forKey: Key.watch)
        UserDefaults.standard.set(kind.id, forKey: Key.kind)
        startRadio()
    }

    private func receive(_ report: WatchRadio.Report) {
        switch report {
        case .search(let state):
            // Answers to a search that was stopped meanwhile say nothing any more.
            if watchID == nil, search != .idle, search != state {
                search = state
                journal.note("Search: \(state)")
            }
        case .found(let watch, let kind, let isPairing):
            guard watchID == nil, search != .idle, let kind = WatchKind.all.first(where: { $0.id == kind }) else { return }
            use(watch, kind, isFirstPairing: isPairing)
        case .phase(let phase):
            self.phase = phase
            if phase != .ready { ringingUntil = nil }
            journal.note("Link: \(phase)")
            trial.link(is: phase)
        case .sharesNotifications(let shares):
            sharesNotifications = shares
            journal.note("Notifications shared by iOS: \(shares)")
        case .note(let text):
            journal.note(text)
        case .store(let store, let known):
            adopt(store, known)
        case .synced(let time):
            lastSync = time
            HomeModel.shared.send(.synced)
            HealthModel.shared.send()
        case .awake:
            HomeModel.shared.send(.wake)
        case .event(.identified(let watch)):
            (name, software) = (watch.name, watch.firmware)
            UserDefaults.standard.set(watch.serial, forKey: Key.serial)
        case .event(.battery(let battery)):
            self.battery = battery.percent
            trial.batteryWasRead()
        case .event(.trace(let line)):
            journal.note(line)
        case .event(.failed(let failure)):
            journal.note("Conversation ended: \(failure)")
        case .event(.find(let result)):
            ringingUntil = result == .ringing ? .now.addingTimeInterval(Double(Self.ringSeconds)) : nil
        case .event(.ready):
            isFirstPairing = false
        case .event(.sync(let event)):
            receive(event)
        case .event(.syncWanted):
            break
        case .event(.interview(let event)):
            receive(event)
        }
    }

    private func receive(_ event: InterviewEvent) {
        switch event {
        case .progress(let done, let of):
            interviewed = (done, of)
        case .answer(let question, let bytes):
            var file = answers ?? InterviewFile()
            do {
                try file.add(question, bytes)
                interviewFile = file.url
            } catch {
                journal.note("Interview: could not be kept: \(error)")
            }
            answers = file
            journal.note("Interview: \(question), \(bytes.count) bytes")
        case .finished, .failed:
            journal.note("Interview: \(event == .finished ? "finished" : "cut off")")
            (interviewed, answers) = (nil, nil)
        }
    }

    private func receive(_ event: SyncEvent) {
        switch event {
        case .started(let pieces):
            fetching = pieces.isEmpty ? nil : (0, pieces.count)
            journal.note("Sync: \(pieces.count) files, \(pieces.reduce(0) { $0 + $1.size }) bytes")
        case .progress:
            break
        case .received(let piece, let bytes):
            fetching?.done += 1
            journal.note("Sync: got \(piece.name), \(bytes.count) bytes")
        case .skipped(let piece):
            fetching?.done += 1
            journal.note("Sync: the watch kept \(piece.name)")
        case .finished:
            fetching = nil
            journal.note("Sync: finished")
            trial.filesWereFetched()
        case .failed:
            fetching = nil
            journal.note("Sync: cut off")
        }
    }
}
