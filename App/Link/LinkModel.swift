import AppCore
import AppSources
import Diagnostics
import Faces
import Foundation
import Observation
import Outland
import ScreenData
import Trails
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
    /// When the watch was last read completely.
    private(set) var lastSync: Date?
    /// Until when the watch rings, after `ringWatch`.
    private(set) var ringingUntil: Date?
    /// Goes up whenever stored data changed: the cue to `read` again.
    private(set) var dataVersion = 0
    let journal = Journal()
    let trial = Trial()
    let settings = SettingsModel()
    let apps: AppsModel
    let routes: ShelfModel<SavedRoute>
    let workouts: ShelfModel<SavedWorkout>
    /// The routes on Outland's map.
    let mapRoutes: MapRoutes
    let trails: TrailsModel
    let faces: FacesModel
    /// The iPhone's notifications, and which of them the watch gets.
    let notices: NoticesModel

    @ObservationIgnored private let radio: WatchRadio
    @ObservationIgnored private var isFirstPairing = false
    /// The watch hears that the app has notices for it.
    @ObservationIgnored private var offersNotices = false
    /// The numbers of the app's own notices whose text the watch has fetched.
    @ObservationIgnored private var takenNotices: Set<UInt32> = []
    /// How often the watch was ready.
    @ObservationIgnored private var conversations = 0
    /// When an app on the watch last asked for something.
    @ObservationIgnored private var lastWeb = Date.distantPast
    @ObservationIgnored private var pace = SyncPace()
    @ObservationIgnored private let stores: Stores
    @ObservationIgnored private var store: WatchStore?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var changes: Task<Void, Never>?
    @ObservationIgnored private var rereading: Task<Void, Never>?

    private static let ringSeconds = 30

    private enum Key {
        static let watch = "watch"
        static let kind = "watchKind"
        static let serial = "watchSerial"
    }

    private init() {
        watchID = UserDefaults.standard.string(forKey: Key.watch).flatMap(UUID.init)
        let saved = UserDefaults.standard.string(forKey: Key.kind)
        let kind = WatchKind.all.first { $0.id == saved } ?? WatchKind.all[0]
        self.kind = kind
        let (reports, inbox) = AsyncStream.makeStream(of: WatchRadio.Report.self)
        let phone = Phone(name: UIDevice.current.name, maker: "Apple", model: UIDevice.current.model,
                          locale: Locale.current.identifier(.icu).split(separator: "@").first.map(String.init) ?? "en_US")
        let stores = Stores(in: .applicationSupportDirectory.appending(path: "watches", directoryHint: .isDirectory))
        self.stores = stores
        let shelf = Self.openShelf()
        let chosen = URL.applicationSupportDirectory.appending(path: "faces", directoryHint: .isDirectory)
        let faceShelf = FaceShelf(folder: chosen, builtIn: FacesModel.builtIn)
        let radio = WatchRadio(phone: phone, kind: kind, stores: stores, shelf: shelf, faces: faceShelf) { inbox.yield($0) }
        self.radio = radio
        let folder = URL.applicationSupportDirectory.appending(path: "apps", directoryHint: .isDirectory)
        let readers = WatchKind.all.compactMap(\.appFile)
        let shop = try? AppShop(folder: folder, hands: radio) { bytes in readers.lazy.compactMap { $0(bytes) }.first }
        let journal = journal
        apps = AppsModel(shop: shop, shelf: shelf, web: URLSessionWeb(), link: radio,
                         cache: folder.appending(path: "watch.json"),
                         pictures: kind.appStore.map(StorePictures.init),
                         around: shelf.map(MapAround.real)) { journal.note($0, $1) }
        func kept(_ name: String) -> URL {
            URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
        }
        routes = ShelfModel(shelf: Shelf(folder: kept("routes")), link: radio, files: kind.routes) {
            journal.note($0, $1)
        }
        mapRoutes = MapRoutes(apps: apps, library: routes)
        let trailTiles = URL.cachesDirectory.appending(path: "trails", directoryHint: .isDirectory)
        trails = TrailsModel(source: TrailFinder(keeping: trailTiles), spot: PhoneSpot.read, find: PlaceSearch.find) {
            journal.note($0, $1)
        }
        workouts = ShelfModel(shelf: Shelf(folder: kept("workouts")), link: radio, files: kind.workouts) {
            journal.note($0, $1)
        }
        faces = FacesModel(shelf: faceShelf, web: URLSessionWeb()) { journal.note($0, $1) }
        faces.follow(is12Hour: Words().hasHalves, hasCalendar: PhoneCalendar.shared.isOn)
        faces.reach(by: FacesModel.Way(hands: radio, app: { [apps] in apps.app(for: AppsModel.faces)?.onWatch?.id },
                                       values: { await FaceValues.now(for: faceShelf) }))
        notices = NoticesModel(file: .applicationSupportDirectory.appending(path: "notices.json")) { journal.note($0, $1) }
        offersNotices = notices.mode == .chosen
        settings.source = self
        notices.link = self
        Task { for await report in reports { self.receive(report) } }
    }

    /// The maps. They can be downloaded again, so they stay out of the iPhone's backup.
    private static func openShelf() -> MapShelf? {
        var folder = URL.applicationSupportDirectory.appending(path: "maps", directoryHint: .isDirectory)
        guard let shelf = try? MapShelf(folder: folder, triesPacking: true) else { return nil }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return shelf
    }

    /// Runs at every launch, also when iOS starts the app in the background to hand it the watch.
    func launch() {
        let isBackground = UIApplication.shared.applicationState == .background
        journal.note("--- Launched\(isBackground ? " in the background" : "")")
        trial.launched()
        CrashNotes.follow()
        Standstill.follow(journal)
        Awakening.arrange()
        removeInterview()
        Ringer.shared.cleanUp()
        WatchHands.arm()
        openRemembered()
        if watchID != nil { startRadio() }
        Transfers.shared.start()
    }

    /// An earlier version left what it read from the watch here; it has been handed over.
    private func removeInterview() {
        let files = (try? FileManager.default.contentsOfDirectory(at: .applicationSupportDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("interview-") {
            try? FileManager.default.removeItem(at: file)
        }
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
        (store, lastSync, ringingUntil, fetching) = (nil, nil, nil, nil)
        changes?.cancel()
        rereading?.cancel()
        settings.reset()
        apps.forgetWatch()
        routes.meet(serial: nil)
        workouts.meet(serial: nil)
        faces.startsOver()
        faces.watch(isThere: false)
        dataVersion += 1
        UserDefaults.standard.removeObject(forKey: Key.watch)
        UserDefaults.standard.removeObject(forKey: Key.serial)
        Glances.shared.clear()
    }

    func readBattery() { radio.readBattery() }
    func reconnect() { radio.restart() }
    /// The app is in front again: asks for the watch, should no request be open, and goes on with what was cut off.
    func wake() {
        radio.wake()
        readAgain()
    }
    func askToShareNotifications() { radio.askToShareNotifications() }

    /// Makes the watch ring or vibrate for a while. False when no watch did.
    @discardableResult
    func ringWatch() async -> Bool {
        let isRinging = await radio.findWatch(seconds: Self.ringSeconds)
        journal.note("Ring the watch: \(isRinging ? "ringing" : "no watch answered")")
        return isRinging
    }

    func stopRinging() { radio.stopFinding() }

    /// An app that was just started finds its watch within a few seconds, or it is away.
    func isThere() async -> Bool {
        guard watchID != nil else { return false }
        let end = Date.now + 12
        while phase != .ready, Date.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        return phase == .ready
    }

    /// Hands one of the app's own notices to the watch. False when no watch is there.
    func send(_ notice: WatchNotice) async -> Bool {
        guard await isThere() else { return false }
        takenNotices.remove(notice.id)
        return await radio.show(notice)
    }

    /// The same, and waits for what becomes of it. False when the watch did not fetch its text: then it shows nothing.
    func show(_ notice: WatchNotice) async -> Bool {
        guard await send(notice) else { return false }
        let end = Date.now + 10
        while !takenNotices.contains(notice.id), Date.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return takenNotices.contains(notice.id)
    }

    /// Tells the watch whether the app has notices for it. It hears that when a conversation starts, so a change makes a
    /// new one. False when the watch does not come back.
    func offerNotices(_ isOn: Bool) async -> Bool {
        guard offersNotices != isOn else { return phase == .ready }
        offersNotices = isOn
        let before = conversations, end = Date.now.addingTimeInterval(45)
        startRadio()
        radio.restart()
        while conversations == before {
            guard Date.now < end, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        // It says what it wants in the first seconds.
        try? await Task.sleep(for: .seconds(3))
        return phase == .ready
    }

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

    /// Asks the watch for the settings pages that no screen shows yet. Its answers go into the report.
    func readForReport() { settings.readForReport(kind.pagesForReport) }

    /// The watch's answers about its settings, for the report. Nil before there are any.
    var settingsAnswers: URL? {
        let file = SettingsAnswers(folder: .applicationSupportDirectory).file
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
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
        if let serial = UserDefaults.standard.string(forKey: Key.serial) {
            apps.meet(serial: serial, product: known?.device.productID)
            routes.meet(serial: serial)
            workouts.meet(serial: serial)
        }
        guard store !== self.store else { return }
        self.store = store
        settings.load(store.settingsMemory, software: software ?? "")
        dataVersion += 1
        changes?.cancel()
        let updates = store.updates()
        changes = Task { for await _ in updates { dataVersion += 1 } }
        readAgain()
    }

    /// After an update of the app, reads the kept files again; everything shows the old values meanwhile. When iOS ends
    /// its time, the next wake goes on where it was.
    private func readAgain() {
        guard let store, rereading == nil else { return }
        rereading = Task(priority: .utility) { [journal] in
            await withBackgroundTime("Reading again") {
                let start = Date.now
                do {
                    let count = try await store.readAgain()
                    guard count > 0 else { return }
                    let seconds = Int(Date.now.timeIntervalSince(start))
                    await journal.note("Read \(count) kept files again in \(seconds) s")
                } catch is CancellationError {
                    await journal.note("Reading the kept files again was cut off, it goes on later")
                } catch {
                    let code = error as NSError
                    await journal.note("Cannot read the kept files again: \(error)", .problem,
                                       live: "Cannot read the kept files again: \(code.domain) \(code.code)")
                }
            }
            rereading = nil
        }
    }

    // MARK: What happened

    private func startRadio() {
        guard let watchID else { return }
        var options = LinkOptions()
        options.isFirstPairing = isFirstPairing
        options.isTracing = true
        options.webHosts = [MapShelf.host, FaceShelf.host]
        options.hasInternet = true
        options.offersNotices = offersNotices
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
                journal.note("Search: \(state)", state == .running ? .normal : .problem)
            }
        case .found(let watch, let kind, let isPairing):
            guard watchID == nil, search != .idle, let kind = WatchKind.all.first(where: { $0.id == kind }) else { return }
            use(watch, kind, isFirstPairing: isPairing)
        case .phase(let phase):
            self.phase = phase
            faces.watch(isThere: phase == .ready)
            if phase != .ready {
                ringingUntil = nil
                settings.disconnected()
            }
            journal.note("Link: \(phase)")
            trial.link(is: phase)
        case .sharesNotifications(let shares):
            sharesNotifications = shares
            journal.note("Notifications shared by iOS: \(shares)")
        case .note(let text, let level, let live):
            journal.note(text, level, live: live)
        case .store(let store, let known):
            adopt(store, known)
        case .synced(let time):
            lastSync = time
            Task { await lookForGap() }
            HomeModel.shared.send(.synced)
            HealthModel.shared.send()
            Glances.shared.refresh(isNew: true)
        case .awake:
            if phase == .ready, pace.isDue(last: lastSync, now: .now) {
                journal.note("Sync: over an hour since the last one")
                Task { await syncNow() }
            }
            readAgain()
            HomeModel.shared.send(.wake)
            Glances.shared.refresh()
        case .event(.identified(let watch)):
            (name, software) = (watch.name, watch.firmware)
            settings.runs(software: watch.firmware)
            UserDefaults.standard.set(watch.serial, forKey: Key.serial)
            apps.meet(serial: watch.serial, product: watch.productNumber)
            routes.meet(serial: watch.serial)
            workouts.meet(serial: watch.serial)
        case .event(.battery(let battery)):
            self.battery = battery.percent
            trial.batteryWasRead()
            Glances.shared.heard(battery: battery.percent)
        case .event(.trace(let line, let live)):
            // A map takes thousands of messages, which would push everything else out of the journal.
            if Date.now.timeIntervalSince(lastWeb) > 2 { journal.note(line, .detail, live: live) }
        case .event(.failed(let failure)):
            journal.note("Conversation ended: \(failure)", .problem)
        case .event(.find(let result)):
            ringingUntil = result == .ringing ? .now.addingTimeInterval(Double(Self.ringSeconds)) : nil
        case .event(.ringPhone(let seconds)):
            Ringer.shared.ring(seconds: seconds, as: name ?? "Watch")
        case .event(.stopRingingPhone):
            Ringer.shared.stop(by: .watch)
        case .event(.ready):
            isFirstPairing = false
            conversations += 1
            // Someone is looking: then a short gap counts, too.
            if UIApplication.shared.applicationState == .active { Task { await syncNow() } }
            apps.watchIsReady()
            routes.watchIsReady()
            workouts.watchIsReady()
            if notices.isPending { Task { await notices.settle() } }
        case .event(.sync(let event)):
            receive(event)
        case .event(.syncWanted):
            break
        case .event(.settings(let event)):
            receive(event)
        case .event(.calendar):
            journal.note("Calendar: the watch asked")
        case .event(.apps(let event)):
            apps.heard(event)
            if case .list = event { faces.handOver() }
        case .event(.file(let event)):
            routes.heard(event)
            workouts.heard(event)
        case .event(.notice(let event)):
            switch event {
            case .wanted(let isWanted): journal.note("Notices: the watch wants \(isWanted ? "them" : "none")")
            case .asked: break  // the trace says what it asked for
            case .taken(let id):
                takenNotices.insert(id)
                journal.note("Notices: \(id) is on the watch")
            case .dismissed(let id): journal.note("Notices: \(id) put away on the watch")
            }
        case .event(.web(let request)):
            // Answered by the radio; its address can hold a position.
            if request.format != .raw { lastWeb = .now }
        }
    }

    /// A sync can end well and bring nothing: for a day in December 2026 the watch held its health data back, and every
    /// sync said "finished".
    private func lookForGap() async {
        guard let newest = await read({ try $0.latest(.heartRate)?.time }) ?? nil else { return }
        let hours = (Int(Date.now.timeIntervalSince1970) - Int(newest)) / 3600
        if hours >= 3 { journal.note("No new heart rate for \(hours) h, although the watch was read", .problem) }
    }

    /// The journal gets page numbers and sizes, never what a page holds.
    private func receive(_ event: SettingsEvent) {
        switch event {
        case .answer(let page, let isValues, let bytes):
            journal.note("Settings: \(isValues ? "values of page" : "page") \(page), \(bytes.count) bytes", .detail)
        case .lost(let page):
            journal.note("Settings: link lost over page \(page)", .problem)
        case .unavailable(let address):
            journal.note("Settings: no answer for page \(address.map { String($0.page) } ?? "one")", .problem)
        default:
            break
        }
        settings.receive(event)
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
            journal.note("Sync: got \(piece.name), \(bytes.count) bytes", .detail)
        case .skipped(let piece):
            fetching?.done += 1
            journal.note("Sync: the watch kept \(piece.name)", .detail)
        case .marked(let count):
            journal.note("Sync: \(count) files stored before are marked as fetched")
        case .finished:
            fetching = nil
            journal.note("Sync: finished")
            trial.filesWereFetched()
        case .failed:
            fetching = nil
            journal.note("Sync: cut off", .problem)
        }
    }
}

extension LinkModel: SettingsSource {
    func ask(_ address: SettingsAddress?) { radio.askSettings(address) }
    func refresh(page: Int) { radio.refreshSettings(page: page) }

    func change(page: Int, row: Int, to change: SettingsChange) {
        // Numbers only: what a list or a menu holds is the owner's.
        switch change {
        case .move(let item, let place): journal.note("Settings: page \(page), item \(item) to place \(place)")
        case .delete(let item): journal.note("Settings: page \(page), item \(item) removed")
        case .add: journal.note("Settings: page \(page), row \(row) added")
        case .menu: journal.note("Settings: page \(page), menu item \(row)")
        default: break
        }
        radio.changeSetting(page: page, row: row, to: change)
    }

    func keep(_ memory: SettingsMemory) { radio.keep(memory) }
}

extension LinkModel: NoticeLink {
    func showsAppNotices() async -> Bool? {
        guard let spot = kind.appNotices, phase == .ready, settings.isLoaded else { return nil }
        if !settings.isLive(spot.page) { settings.open(SettingsAddress(page: spot.page)) }
        await wait { settings.isLive(spot.page) || settings.failed.contains(spot.page) }
        return isOn(spot)
    }

    func setAppNotices(_ isOn: Bool) async -> Bool {
        guard let spot = kind.appNotices, settings.isLive(spot.page) else { return false }
        settings.change(page: spot.page, row: spot.row, to: .toggle(isOn))
        // It shows the change at once; the watch's answer may take it back.
        try? await Task.sleep(for: .seconds(2))
        return self.isOn(spot) == isOn
    }

    private func isOn(_ spot: WatchKind.NoticeSwitch) -> Bool? {
        guard settings.isLive(spot.page), case .toggle(let isOn, _) = settings.page(spot.page)?.row(spot.row)?.control
        else { return nil }
        return isOn
    }

    private func wait(for isDone: () -> Bool) async {
        let end = Date.now + 10
        while !isDone(), phase == .ready, Date.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }
}
