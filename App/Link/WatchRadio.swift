@preconcurrency import CoreBluetooth
import Foundation
import WatchLink

/// The iPhone's Bluetooth. It obeys `LinkKeeper`, tells it what happens, and moves the packets.
///
/// All state is touched on `queue` only, which is also where Core Bluetooth calls back.
final class WatchRadio: NSObject, @unchecked Sendable {
    enum Report: Sendable {
        case phase(LinkKeeper.Phase)
        case event(WatchEvent)
        /// Whether iOS shares this phone's notifications with the watch.
        case sharesNotifications(Bool)
        case note(String)
    }

    private let service = CBUUID(string: "6A4E2800-667B-11E3-949A-0800200C9A66")
    private let fromWatch = CBUUID(string: "6A4E2810-667B-11E3-949A-0800200C9A66")
    private let toWatch = CBUUID(string: "6A4E2820-667B-11E3-949A-0800200C9A66")

    private let queue = DispatchQueue(label: "watch-radio", qos: .userInitiated)
    private let report: @Sendable (Report) -> Void
    private let shelf: FileShelf
    private var keeper: LinkKeeper
    private var central: CBCentralManager?
    private var watchID: UUID?
    private var peripheral: CBPeripheral?
    private var inbox: CBCharacteristic?
    private var outbox: CBCharacteristic?
    private var hasWritten = false
    private var requiresNotifications = false
    private var lastPhase = LinkKeeper.Phase.idle
    private lazy var alarm: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.work() }
        timer.activate()
        return timer
    }()

    init(phone: Phone, shelf: FileShelf, report: @escaping @Sendable (Report) -> Void) {
        keeper = LinkKeeper(phone: phone)
        self.shelf = shelf
        self.report = report
    }

    // MARK: What the app wants

    /// Connect to the watch and stay connected. Call it while the app launches: iOS then hands back a link it kept.
    func start(watch id: UUID, _ options: WatchConnection.Options) {
        queue.async { [self] in
            if watchID != id { peripheral = nil }
            watchID = id
            keeper.start(options)
            if central == nil {
                central = CBCentralManager(delegate: self, queue: queue,
                                           options: [CBCentralManagerOptionRestoreIdentifierKey: "watch"])
            }
            work()
        }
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

    func readBattery() {
        queue.async { [self] in
            keeper.askBattery()
            work()
        }
    }

    /// Fetches every file that is not on the shelf yet and leaves the watch as it is.
    private func sync() {
        keeper.startSync(marksSynced: false, wish: { [shelf] file in
            file.kind.type == 128 && !shelf.has(file) ? .fetch : .ignore
        }, now: Self.now)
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
        // Blocked: Core Bluetooth says when it has room again. The second look covers the times it does not.
        let next = keeper.hasPacket(now: now) ? now + 0.25 : keeper.deadline
        if let next {
            alarm.schedule(deadline: .now() + max(0, next - now), leeway: .milliseconds(2))
        } else {
            alarm.schedule(deadline: .distantFuture)
        }
    }

    private func handle(_ event: WatchEvent) {
        report(.event(event))
        switch event {
        case .ready, .syncWanted:
            sync()
        case .sync(.received(let file, let bytes)):
            keeper.stored(shelf.keep(file, bytes), now: Self.now)
        default:
            return
        }
        queue.async { [self] in work() }  // sends what this led to
    }

    private func send() {
        guard let peripheral, let outbox else {
            _ = keeper.nextPacket(now: Self.now)  // lets it notice that time is up
            return
        }
        // Before the first write Core Bluetooth can claim to have no room, so the first packet goes out regardless.
        while !hasWritten || peripheral.canSendWriteWithoutResponse, let packet = keeper.nextPacket(now: Self.now) {
            hasWritten = true
            peripheral.writeValue(Data(packet), for: outbox, type: .withoutResponse)
        }
    }

    private func obey(_ command: LinkKeeper.Command) {
        guard let central, central.state == .poweredOn else { return }
        switch command {
        case .connect(let delay):
            guard let watch = findPeripheral(central) else {
                return report(.note("iOS does not know this watch yet"))
            }
            if watch.state == .connected {
                return linked(watch)
            }
            var options: [String: Any] = [CBConnectPeripheralOptionEnableAutoReconnect: true]
            if requiresNotifications { options[CBConnectPeripheralOptionRequiresANCS] = true }
            if delay > 0 { options[CBConnectPeripheralOptionStartDelayKey] = NSNumber(value: delay) }
            central.connect(watch, options: options)
        case .openChannel:
            peripheral?.discoverServices([service])
        case .disconnect:
            if let peripheral { central.cancelPeripheralConnection(peripheral) }
        }
    }

    private func findPeripheral(_ central: CBCentralManager) -> CBPeripheral? {
        if peripheral == nil, let watchID {
            peripheral = central.retrievePeripherals(withIdentifiers: [watchID]).first
        }
        peripheral?.delegate = self
        return peripheral
    }

    private func linked(_ watch: CBPeripheral) {
        (inbox, outbox, hasWritten) = (nil, nil, false)
        report(.sharesNotifications(watch.ancsAuthorized))
        keeper.connected(now: Self.now)
        work()
    }

    private func lost(_ error: (any Error)?, systemReconnects: Bool) {
        if let error { report(.note("Link lost: \(Self.describe(error))")) }
        (inbox, outbox) = (nil, nil)
        keeper.dropped(systemReconnects: systemReconnects, now: Self.now)
        work()
    }

    private func channelFailed(_ reason: String) {
        report(.note(reason))
        keeper.channelFailed()
        work()
    }

    private static func describe(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.localizedDescription) [\(error.domain) \(error.code)]"
    }
}

extension WatchRadio: CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        let kept = state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        peripheral = kept.first { $0.identifier == watchID } ?? peripheral
        peripheral?.delegate = self
        report(.note("Restarted by iOS, \(kept.count) link(s) kept"))
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        report(.note("Bluetooth state \(central.state.rawValue)"))
        if central.state != .poweredOn { (inbox, outbox) = (nil, nil) }
        keeper.radio(isOn: central.state == .poweredOn)
        work()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        linked(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        lost(error, systemReconnects: false)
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
        guard let found = peripheral.services?.first(where: { $0.uuid == service }) else {
            return channelFailed("Watch service not found. \(error.map(Self.describe) ?? "")")
        }
        peripheral.discoverCharacteristics([fromWatch, toWatch], for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: (any Error)?) {
        let found = service.characteristics ?? []
        guard let inbox = found.first(where: { $0.uuid == fromWatch }),
              let outbox = found.first(where: { $0.uuid == toWatch }) else {
            return channelFailed("Watch channel not found. \(error.map(Self.describe) ?? "")")
        }
        (self.inbox, self.outbox) = (inbox, outbox)
        if inbox.isNotifying {
            open(peripheral)
        } else {
            peripheral.setNotifyValue(true, for: inbox)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard characteristic == inbox else { return }
        guard characteristic.isNotifying else {
            return channelFailed("Watch channel stays closed. \(error.map(Self.describe) ?? "")")
        }
        open(peripheral)
    }

    private func open(_ peripheral: CBPeripheral) {
        let size = peripheral.maximumWriteValueLength(for: .withoutResponse)
        report(.note("Channel open, \(size) bytes per packet"))
        keeper.channelOpened(packetSize: size, now: Self.now)
        work()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard characteristic == inbox, let value = characteristic.value else { return }
        keeper.receive([UInt8](value), now: Self.now)
        work()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        work()
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        if invalidatedServices.contains(where: { $0.uuid == service }) {
            report(.note("The watch changed its services"))
            keeper.restart()
            work()
        }
    }
}
