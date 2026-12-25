import AppCore
@preconcurrency import CoreBluetooth
import AppSources
import Diagnostics
import Faces
import Foundation
import Outland
import WatchLink
import WatchStore

/// The iPhone's Bluetooth. It obeys `LinkKeeper`, tells it what happens, and moves the packets.
///
/// All state is touched on `queue` only, which is also where Core Bluetooth calls back. What the watch sends is stored
/// on `filing`, so that a slow write never holds up the packets.
final class WatchRadio: NSObject, @unchecked Sendable {
    enum Report: Sendable {
        case phase(LinkKeeper.Phase)
        case event(WatchEvent)
        /// How looking for a new watch goes, until it is found.
        case search(LinkModel.Search)
        case found(UUID, kind: String, isPairing: Bool)
        /// Whether iOS shares this phone's notifications with the watch.
        case sharesNotifications(Bool)
        /// A line of the journal, and what the live log says of it where that is not the same (`Journal.note`).
        case note(String, LogLevel = .normal, live: String? = nil)
        /// The watch has introduced itself and its data is at hand.
        case store(WatchStore, KnownWatch?)
        /// Everything of a sync is stored.
        case synced(Date)
        /// The link woke the app; at most once a minute.
        case awake
    }

    private let queue = DispatchQueue(label: "watch-radio", qos: .userInitiated)
    private let filing = DispatchQueue(label: "watch-filing", qos: .userInitiated)
    private let report: @Sendable (Report) -> Void
    private let stores: Stores
    /// Answers Outland on the watch.
    private let shelf: MapShelf?
    /// Answers the watch face.
    private let faces: FaceShelf
    /// Where `filing` writes to.
    private var filed: WatchStore?
    private var store: WatchStore?
    /// The newest answer about each settings page, for the report.
    private let answers = SettingsAnswers(folder: .applicationSupportDirectory)
    private let faults = WatchFaults(folder: .applicationSupportDirectory)
    /// Counts the conversations: an answer about a piece is only for the one that sent it.
    private var conversationNumber = 0
    private var lastAwake = -Double.infinity
    /// The last sync did not get through: the next conversation goes on with it.
    private var isSyncOpen = false
    /// How strong the watch was heard last, in dBm: it tells a loss by distance from others.
    private var signal: (strength: Int, at: Double)?
    private var signalAsked = -Double.infinity
    private let finding = OpenQuestion<Bool>()
    private let telling = OpenQuestion<Bool>()
    private let reading = OpenQuestion<[String: String]>()
    private let waking = OpenQuestion<Bool>()
    private let phone: Phone
    private var kind: WatchKind
    private var keeper: LinkKeeper
    private var central: CBCentralManager?
    private var search: WatchSearch?
    /// Counts the looks around: only the last one is followed by another.
    private var lookNumber = 0
    private var watchID: UUID?
    private var peripheral: CBPeripheral?
    /// The one iOS kept while it had the app closed. It always says that notifications are not shared (89 of 89 times), one
    /// that was fetched says what is true.
    private weak var kept: CBPeripheral?
    /// What notifies and what is written to, by channel number.
    private var inboxes: [Int: CBCharacteristic] = [:]
    private var outboxes: [Int: CBCharacteristic] = [:]
    private var hasWritten = false
    private var requiresNotifications = false
    private var isKeptAwake = false
    private var lastPhase = LinkKeeper.Phase.idle
    private lazy var alarm: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.work() }
        timer.activate()
        return timer
    }()

    init(phone: Phone, kind: WatchKind, stores: Stores, shelf: MapShelf?, faces: FaceShelf,
         report: @escaping @Sendable (Report) -> Void) {
        self.phone = phone
        self.kind = kind
        keeper = LinkKeeper(phone: phone, conversation: kind.conversation)
        self.stores = stores
        self.shelf = shelf
        self.faces = faces
        self.report = report
    }

    // MARK: What the app wants

    /// Connect to the watch and stay connected. Call it while the app launches: iOS then hands back a link it kept.
    func start(watch id: UUID, as kind: WatchKind, _ options: LinkOptions) {
        queue.async { [self] in
            endSearch()
            if peripheral?.identifier != id { peripheral = nil }
            if watchID != id {
                store = nil
                filing.async { [self] in filed = nil }
            }
            watchID = id
            if kind.id != self.kind.id {  // another brand talks in its own way
                keeper.stop()
                work()
                self.kind = kind
                keeper = LinkKeeper(phone: phone, conversation: kind.conversation)
                keeper.radio(isOn: central?.state == .poweredOn)
            }
            keeper.start(options)
            if central == nil { makeCentral(warnsWhenOff: false) }
            work()
        }
    }

    private func makeCentral(warnsWhenOff: Bool) {
        central = CBCentralManager(delegate: self, queue: queue, options: [
            CBCentralManagerOptionRestoreIdentifierKey: "watch",
            CBCentralManagerOptionShowPowerAlertKey: warnsWhenOff,
        ])
    }

    /// Looks for a new watch until one is found or `stopSearch` is called. The first time iOS asks for Bluetooth.
    func search(for kinds: [WatchKind]) {
        queue.async { [self] in
            search = WatchSearch(kinds: kinds)
            if central == nil { makeCentral(warnsWhenOff: true) } else { look() }
        }
    }

    func stopSearch() {
        queue.async { [self] in endSearch() }
    }

    private func look() {
        guard let central, let search else { return }
        lookNumber += 1
        switch central.state {
        case .poweredOn: break
        case .poweredOff, .unsupported: return report(.search(.bluetoothOff))
        case .unauthorized: return report(.search(.notAllowed))
        default: return  // the next state follows
        }
        report(.search(.running))
        if let find = search.held(by: central) { return found(find, how: "held by iOS") }
        if !central.isScanning {
            // The names of the devices iOS holds can be the owner's: they stay on the phone.
            report(.note("No watch among what iOS holds (\(search.candidates(heldBy: central))), looking for broadcasts",
                         live: "No watch among what iOS holds, looking for broadcasts"))
            central.scanForPeripherals(withServices: nil)
        }
        // iOS can take a watch back at any moment, and from then on it is silent.
        queue.asyncAfter(deadline: .now() + 2) { [self, number = lookNumber] in
            if number == lookNumber { look() }
        }
    }

    private func found(_ find: WatchSearch.Find, how: String) {
        endSearch()
        peripheral = find.watch
        let pairing = find.isPairing ? ", pairing" : ""
        report(.note("Found \(find.watch.name ?? "a watch") \(how)\(pairing)", live: "Found a watch \(how)\(pairing)"))
        report(.found(find.watch.identifier, kind: find.kind.id, isPairing: find.isPairing))
    }

    private func endSearch() {
        guard search != nil else { return }
        search = nil
        lookNumber += 1
        if let central, central.isScanning { central.stopScan() }
    }

    func stop() {
        queue.async { [self] in
            keeper.stop()
            work()
        }
    }

    func restart() {
        queue.async { [self] in
            keeper.restart()
            work()
        }
    }

    /// The app came to life again, by its owner or by iOS: asks for the watch, should no request be open.
    func wake() {
        queue.async { [self] in hurry() }
    }

    func readBattery() {
        queue.async { [self] in
            keeper.askBattery()
            work()
        }
    }

    /// Makes the watch ring or vibrate. False when none answered that it does.
    func findWatch(seconds: Int) async -> Bool {
        await wait(for: finding, seconds: 10) { $0.findWatch(seconds: seconds) } ?? false
    }

    func stopFinding() {
        queue.async { [self] in
            keeper.stopFinding()
            work()
        }
    }

    /// Puts one of the app's own notices on the watch. False when none is there.
    func show(_ notice: WatchNotice) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                done.resume(returning: keeper.showNotice(notice, now: Self.now))
                work()
            }
        }
    }

    /// Asks the watch for a page of its settings; nil is the first one.
    func askSettings(_ address: SettingsAddress?) {
        queue.async { [self] in
            _ = keeper.askSettings(address, now: Self.now)
            work()
        }
    }

    func refreshSettings(page: Int) {
        queue.async { [self] in
            keeper.refreshSettings(page: page, now: Self.now)
            work()
        }
    }

    func changeSetting(page: Int, row: Int, to change: SettingsChange) {
        queue.async { [self] in
            _ = keeper.changeSetting(page: page, row: row, to: change, now: Self.now)
            work()
        }
    }

    /// Writes into the watch's data what is to be kept of its settings.
    func keep(_ memory: SettingsMemory) {
        filing.async { [self] in try? filed?.remember(memory) }
    }

    /// False when no watch is connected to be read.
    func syncNow() async -> Bool {
        await withCheckedContinuation { done in
            filing.async { [self] in
                queue.async { [self] in
                    done.resume(returning: sync())
                    work()
                }
            }
        }
    }

    private func install(_ app: AppPackage, _ done: CheckedContinuation<Bool, Never>) {
        done.resume(returning: keeper.install(app, now: Self.now))
        work()
    }

    /// Asks the watch something, and waits for the event with its answer. Nil without one. `ask` is false when no watch
    /// is there.
    private func wait<Answer: Sendable>(for question: OpenQuestion<Answer>, seconds: Double,
                                        _ ask: @escaping @Sendable (inout LinkKeeper) -> Bool) async -> Answer? {
        await withCheckedContinuation { done in
            queue.async { [self] in
                question.end(nil)
                guard ask(&keeper) else { return done.resume(returning: nil) }
                question.begin(done, seconds: seconds, on: queue)
                work()
            }
        }
    }

    /// Fetches everything that is not stored yet, and tells the watch what is: without that it hides new health data.
    private func sync() -> Bool {
        guard let store, keeper.phase == .ready else { return false }
        keeper.startSync(marksSynced: true, wish: { [store, faults] piece in
            piece.isFault ? faults.wish(for: piece) : store.wish(for: piece)
        }, now: Self.now)
        return true
    }

    /// The journal gets what can be read of it: it is there to find the cause.
    private func keep(fault piece: WatchPiece, _ bytes: [UInt8]) -> Bool {
        report(.note("The watch reports a fault: \(piece.name), \(bytes.count) bytes", .problem))
        for line in WatchFaults.words(bytes) { report(.note("| \(line)")) }
        return faults.keep(piece, bytes)
    }

    /// Connects again and has iOS ask whether the watch may show this phone's notifications.
    func askToShareNotifications() {
        queue.async { [self] in
            requiresNotifications = true
            keeper.restart()
            work()
        }
    }

    // MARK: Obeying the keeper

    private static var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    private func work() {
        send()
        for command in keeper.takeCommands() { obey(command) }
        for event in keeper.takeEvents() { handle(event) }
        if keeper.phase != lastPhase {
            lastPhase = keeper.phase
            report(.phase(keeper.phase))
        }
        let now = Self.now
        if let pause = keeper.pauseLeft(now: now), !isKeptAwake { keepAwake(pause) }
        if now - lastAwake >= 60 {
            lastAwake = now
            report(.awake)
        }
        if keeper.phase == .ready, now - signalAsked >= 10 {
            signalAsked = now
            peripheral?.readRSSI()  // asks this iPhone's radio, nothing goes to the watch
        }
        // Without room Core Bluetooth says when it has some again; the keeper's looks cover the times it does not.
        if let next = keeper.deadline {
            alarm.schedule(deadline: .now() + max(0, next - now), leeway: .milliseconds(2))
        } else {
            alarm.schedule(deadline: .distantFuture)
        }
    }

    /// Asleep the app would never make its next request, and nothing else brings the watch back. So it stays awake
    /// through the pause, and iOS ends the pause when it allows no more.
    private func keepAwake(_ seconds: Double) {
        isKeptAwake = true
        report(.note("Next request in \(Int(seconds.rounded(.up))) s"))
        Task { [self] in
            await withBackgroundTime("Watch link", atItsEnd: { [self] in queue.sync { hurry() } }) {
                try? await Task.sleep(for: .seconds(seconds))
            }
            queue.async { [self] in
                isKeptAwake = false
                work()
            }
        }
    }

    private func hurry() {
        let isAsked = peripheral?.state == .connecting
        if keeper.phase == .connecting, !isAsked { report(.note("No request is open: asking now")) }
        keeper.hurry(isAsked: isAsked)
        work()
    }

    private func handle(_ event: WatchEvent) {
        report(.event(event))
        switch event {
        case .identified(let watch):
            conversationNumber += 1
            open(watch)
        case .ready, .syncWanted:
            // Behind what is being filed, so that the store is open by then.
            filing.async { [self] in
                let last = filed?.knownWatch?.synced
                queue.async { [self] in
                    if event == .syncWanted || isSyncOpen || SyncPace.isDue(afterGap: last, now: .now) { _ = sync() }
                    work()
                }
            }
        case .web(let request) where request.format == .raw:
            Task { [self, number = conversationNumber, weather = kind.weather] in
                await withBackgroundTime("Watch's internet") { [self] in
                    let answer = await WatchInternet.fetch(request)
                    if let hours = weather(request, answer) {
                        Skies.keep(hours)
                        report(.note("Briefing: \(hours.count) hours of weather, \(hours.count { $0.sky != .dry }) of them wet"))
                    }
                    report(.note(WatchInternet.words(request, answer), WatchInternet.level(answer)))
                    queue.async { [self] in
                        guard number == conversationNumber else { return }
                        keeper.answerWeb(request, with: answer, now: Self.now)
                        work()
                    }
                }
            }
        case .web(let request) where URL(string: request.address)?.host() == FaceShelf.host:
            Task { [self, number = conversationNumber] in
                await withBackgroundTime("Watch face") { [self] in
                    let answer = faces.answer(request, values: await FaceValues.now(for: faces))
                    queue.async { [self] in
                        guard number == conversationNumber else { return }
                        keeper.answerWeb(request, with: answer, now: Self.now)
                        work()
                    }
                }
            }
        case .web(let request):
            // Here and now, with no network: it has to work in a moment of background time.
            let answer = shelf?.answer(request) ?? .unreachable
            queue.async { [self, number = conversationNumber] in
                guard number == conversationNumber else { return }
                keeper.answerWeb(request, with: answer, now: Self.now)
                work()
            }
        case .battery(let battery):
            filing.async { [self] in try? filed?.remember(battery: battery.percent) }
        case .find(let result):
            finding.end(result != .failed)
        case .apps(.told(_, let isKept, let code)):
            if !isKept { report(.note("Apps: options not kept, the watch said \(code.map(String.init) ?? "nothing")")) }
            telling.end(isKept)
        case .apps(.woken(_, _, let isTaken)):
            waking.end(isTaken)
        case .apps(.options(_, let options)):
            reading.end(options)
        case .settings(.answer(let page, let isValues, let bytes)):
            filing.async { [self] in try? answers.keep(page: page, isValues: isValues, bytes: bytes) }
        case .calendar(let request):
            filing.async { [self, number = conversationNumber] in
                let events = PhoneCalendar.events(for: request)
                report(.note("Calendar: \(events.count) events"))
                queue.async { [self] in
                    guard number == conversationNumber else { return }
                    keeper.answerCalendar(request, with: events, now: Self.now)
                    work()
                }
            }
        case .sync(.received(let piece, let bytes)):
            filing.async { [self, number = conversationNumber] in
                let isSafe = piece.isFault ? keep(fault: piece, bytes) : filed?.keep(piece, bytes) ?? false
                if !isSafe { report(.note("Sync: could not store \(piece.name)", .problem)) }
                queue.async { [self] in
                    guard number == conversationNumber else { return }
                    keeper.stored(isSafe, now: Self.now)
                    work()
                }
            }
        case .sync(.failed):
            isSyncOpen = true
        case .sync(.finished):
            isSyncOpen = false
            filing.async { [self] in
                let time = Date.now
                try? filed?.remember(synced: time)
                report(.synced(time))
            }
        default:
            break
        }
    }

    private func open(_ watch: WatchIdentity) {
        let reader = kind.reader
        filing.async { [self] in
            do {
                let store = try stores.store(serial: watch.serial, reader: reader)
                try store.remember(watch)
                filed = store
                report(.store(store, store.knownWatch))
            } catch {
                filed = nil
                let code = error as NSError
                report(.note("Cannot open the watch's data: \(error)", .problem,
                             live: "Cannot open the watch's data: \(code.domain) \(code.code)"))
            }
            queue.async { [self, filed] in store = filed }
        }
    }

    private func send() {
        guard let peripheral, !outboxes.isEmpty else {
            _ = keeper.nextPacket(now: Self.now)  // lets it notice that time is up
            return
        }
        // Before the first write Core Bluetooth can claim to have no room, so the first packet goes out regardless.
        while !hasWritten || peripheral.canSendWriteWithoutResponse {
            guard let packet = keeper.nextPacket(now: Self.now) else { return }
            guard let outbox = outboxes[packet.channel] else { continue }
            hasWritten = true
            peripheral.writeValue(Data(packet.bytes), for: outbox, type: .withoutResponse)
        }
        keeper.radioIsFull(now: Self.now)
    }

    private func obey(_ command: LinkKeeper.Command) {
        guard let central, central.state == .poweredOn else { return }
        switch command {
        case .connect:
            var options: [String: Any] = [CBConnectPeripheralOptionEnableAutoReconnect: true]
            if requiresNotifications { options[CBConnectPeripheralOptionRequiresANCS] = true }
            connect(central, options)
        case .connectPlainly:
            report(.note("Connecting without options"))
            peripheral = nil  // fetched anew, in case its old object is what iOS did not take
            connect(central)
        case .openChannels:
            peripheral?.discoverServices(kind.channels.map { CBUUID(string: $0.service) })
        case .disconnect:
            if let peripheral { central.cancelPeripheralConnection(peripheral) }
        }
    }

    private func connect(_ central: CBCentralManager, _ options: [String: Any]? = nil) {
        guard let watch = findPeripheral(central) else { return report(.note("iOS does not know this watch yet", .problem)) }
        watch.state == .connected ? linked(watch) : central.connect(watch, options: options)
    }

    private func findPeripheral(_ central: CBCentralManager) -> CBPeripheral? {
        if peripheral == nil, let watchID {
            peripheral = central.retrievePeripherals(withIdentifiers: [watchID]).first
        }
        peripheral?.delegate = self
        return peripheral
    }

    private func forgetChannels() {
        (inboxes, outboxes) = ([:], [:])
    }

    private func linked(_ watch: CBPeripheral) {
        forgetChannels()
        hasWritten = false
        if watch.ancsAuthorized || watch !== kept { report(.sharesNotifications(watch.ancsAuthorized)) }
        keeper.connected(now: Self.now)
        work()
    }

    private func lost(_ error: (any Error)?, systemReconnects: Bool = false) {
        if let error {
            let heard = signal.map { ", signal \($0.strength) dBm \(Int(Self.now - $0.at)) s before" } ?? ""
            report(.note("Link lost: \(Self.describe(error))\(heard)"))
        }
        (signal, signalAsked) = (nil, -.infinity)
        forgetChannels()
        finding.end(nil)
        telling.end(nil)
        reading.end(nil)
        waking.end(nil)
        let loss: LinkKeeper.Loss = switch (error as? CBError)?.code {
        case .connectionTimeout, .encryptionTimedOut, .connectionFailed: .signal
        case .invalidParameters: .refused
        default: .ended
        }
        keeper.dropped(loss, systemReconnects: systemReconnects, now: Self.now)
        work()
    }

    private func channelFailed(_ reason: String) {
        report(.note(reason, .problem))
        keeper.channelFailed()
        work()
    }

    private static func describe(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.localizedDescription) [\(error.domain) \(error.code)]"
    }
}

/// A question whose answer comes as an event. Only one is open: a new one, its time or the end of the link ends it
/// without an answer. Touched on the radio's queue only.
private final class OpenQuestion<Answer: Sendable>: @unchecked Sendable {
    private var done: CheckedContinuation<Answer?, Never>?
    private var number = 0

    func begin(_ done: CheckedContinuation<Answer?, Never>, seconds: Double, on queue: DispatchQueue) {
        self.done = done
        number += 1
        queue.asyncAfter(deadline: .now() + seconds) { [self, number] in
            if number == self.number { end(nil) }
        }
    }

    func end(_ answer: Answer?) {
        done?.resume(returning: answer)
        done = nil
    }
}

extension WatchRadio: FaceHands {
    func tellApp(id: String, _ options: [String: String]) async -> Bool {
        await wait(for: telling, seconds: 15) { $0.tellApp(id: id, options, now: Self.now) } ?? false
    }

    func options(ofApp id: String) async -> [String: String]? {
        await wait(for: reading, seconds: 2) { $0.askOptions(id: id, now: Self.now) }
    }

    func wakeApp(id: String, by way: WakeWay) async -> Bool {
        await wait(for: waking, seconds: 12) { [self] keeper in
            (way != .channel || outboxes[1] != nil) && keeper.wakeApp(id: id, by: way, now: Self.now)
        } ?? false
    }
}

extension WatchRadio: AppsLink {
    func install(_ app: AppPackage) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in install(app, done) }
        }
    }

    func cancelInstall(id: String) async {
        queue.async { [self] in
            keeper.cancelInstall(id: id, now: Self.now)
            work()
        }
    }

    func askApps() async {
        queue.async { [self] in
            _ = keeper.askApps(now: Self.now)
            work()
        }
    }

    func removeApp(_ app: WatchApp) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                done.resume(returning: keeper.removeApp(app, now: Self.now))
                work()
            }
        }
    }

    func openApp(id: String) async {
        queue.async { [self] in
            _ = keeper.openApp(id: id, now: Self.now)
            work()
        }
    }
}

extension WatchRadio: SendingLink {
    func sendFile(_ file: OutgoingFile) async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                done.resume(returning: keeper.sendFile(file, now: Self.now))
                work()
            }
        }
    }

    func cancelFile(id: String) async {
        queue.async { [self] in
            keeper.cancelFile(id: id, now: Self.now)
            work()
        }
    }
}

extension WatchRadio: CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        let all = state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        kept = all.first { $0.identifier == watchID }
        peripheral = kept ?? peripheral
        peripheral?.delegate = self
        report(.note("Restarted by iOS, \(all.count) link(s) kept"))
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        report(.note("Bluetooth state \(central.state.rawValue)"))
        if central.state != .poweredOn { forgetChannels() }
        keeper.radio(isOn: central.state == .poweredOn)
        work()
        look()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        if let find = search?.recognise(peripheral, advertisementData) { found(find, how: "broadcasting, \(rssi) dBm") }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        linked(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        lost(error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        timestamp: CFAbsoluteTime, isReconnecting: Bool, error: (any Error)?) {
        lost(error, systemReconnects: isReconnecting)
    }

    func centralManager(_ central: CBCentralManager, didUpdateANCSAuthorizationFor peripheral: CBPeripheral) {
        report(.sharesNotifications(peripheral.ancsAuthorized))
    }
}

extension WatchRadio: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        for channel in kind.channels {
            let service = CBUUID(string: channel.service)
            guard let found = peripheral.services?.first(where: { $0.uuid == service }) else {
                if channel.isExtra { continue }
                return channelFailed("Watch service not found. \(error.map(Self.describe) ?? "")")
            }
            peripheral.discoverCharacteristics(
                [CBUUID(string: channel.fromWatch), CBUUID(string: channel.toWatch)], for: found)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: (any Error)?) {
        guard let index = kind.channels.firstIndex(where: { CBUUID(string: $0.service) == service.uuid }) else { return }
        let found = service.characteristics ?? []
        let (from, to) = (CBUUID(string: kind.channels[index].fromWatch), CBUUID(string: kind.channels[index].toWatch))
        guard let inbox = found.first(where: { $0.uuid == from }),
              let outbox = found.first(where: { $0.uuid == to }) else {
            if kind.channels[index].isExtra { return }
            return channelFailed("Watch channel not found. \(error.map(Self.describe) ?? "")")
        }
        (inboxes[index], outboxes[index]) = (inbox, outbox)
        if inbox.isNotifying {
            opened(index, peripheral)
        } else {
            peripheral.setNotifyValue(true, for: inbox)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard let index = inboxes.first(where: { $0.value == characteristic })?.key else { return }
        guard characteristic.isNotifying else {
            let why = error.map(Self.describe) ?? ""
            guard kind.channels[index].isExtra else { return channelFailed("Watch channel stays closed. \(why)") }
            report(.note("Channel \(index) stays closed. \(why)"))
            return (inboxes[index], outboxes[index]) = (nil, nil)
        }
        opened(index, peripheral)
    }

    /// The link is open once every channel it needs notifies.
    private func opened(_ index: Int, _ peripheral: CBPeripheral) {
        let needed = kind.channels.indices.filter { !kind.channels[$0].isExtra }
        guard needed.contains(index), needed.allSatisfy({ inboxes[$0]?.isNotifying == true }) else { return }
        let size = peripheral.maximumWriteValueLength(for: .withoutResponse)
        report(.note("Channel open, \(size) bytes per packet"))
        keeper.channelsOpened(packetSize: size, now: Self.now)
        work()
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI strength: NSNumber, error: (any Error)?) {
        if error == nil { signal = (strength.intValue, Self.now) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard let channel = inboxes.first(where: { $0.value == characteristic })?.key,
              let value = characteristic.value else { return }
        keeper.receive(Packet(channel: channel, [UInt8](value)), now: Self.now)
        work()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        work()
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        let services = kind.channels.map { CBUUID(string: $0.service) }
        if invalidatedServices.contains(where: { services.contains($0.uuid) }) {
            report(.note("The watch changed its services"))
            keeper.restart()
            work()
        }
    }
}
