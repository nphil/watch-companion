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

    private let queue = DispatchQueue(label: "watch-radio", qos: .userInitiated)
    private let report: @Sendable (Report) -> Void
    private let shelf: FileShelf
    private let phone: Phone
    private var kind: WatchKind
    private var keeper: LinkKeeper
    private var central: CBCentralManager?
    private var watchID: UUID?
    private var peripheral: CBPeripheral?
    /// What notifies and what is written to, by channel number.
    private var inboxes: [Int: CBCharacteristic] = [:]
    private var outboxes: [Int: CBCharacteristic] = [:]
    private var hasWritten = false
    private var requiresNotifications = false
    private var lastPhase = LinkKeeper.Phase.idle
    private lazy var alarm: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.work() }
        timer.activate()
        return timer
    }()

    init(phone: Phone, kind: WatchKind, shelf: FileShelf, report: @escaping @Sendable (Report) -> Void) {
        self.phone = phone
        self.kind = kind
        keeper = LinkKeeper(phone: phone, conversation: kind.conversation)
        self.shelf = shelf
        self.report = report
    }

    // MARK: What the app wants

    /// Connect to the watch and stay connected. Call it while the app launches: iOS then hands back a link it kept.
    func start(watch id: UUID, as kind: WatchKind, _ options: LinkOptions) {
        queue.async { [self] in
            if watchID != id { peripheral = nil }
            watchID = id
            if kind.id != self.kind.id {  // another brand talks in its own way
                keeper.stop()
                work()
                self.kind = kind
                keeper = LinkKeeper(phone: phone, conversation: kind.conversation)
                keeper.radio(isOn: central?.state == .poweredOn)
            }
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

    /// Fetches everything that is not on the shelf yet and leaves the watch as it is.
    private func sync() {
        keeper.startSync(marksSynced: false, wish: { [shelf] piece in shelf.has(piece) ? .ignore : .fetch },
                         now: Self.now)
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
        case .sync(.received(let piece, let bytes)):
            keeper.stored(shelf.keep(piece, bytes), now: Self.now)
        default:
            return
        }
        queue.async { [self] in work() }  // sends what this led to
    }

    private func send() {
        guard let peripheral, !outboxes.isEmpty else {
            _ = keeper.nextPacket(now: Self.now)  // lets it notice that time is up
            return
        }
        // Before the first write Core Bluetooth can claim to have no room, so the first packet goes out regardless.
        while !hasWritten || peripheral.canSendWriteWithoutResponse, let packet = keeper.nextPacket(now: Self.now) {
            guard let outbox = outboxes[packet.channel] else { continue }
            hasWritten = true
            peripheral.writeValue(Data(packet.bytes), for: outbox, type: .withoutResponse)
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
        case .openChannels:
            peripheral?.discoverServices(kind.channels.map { CBUUID(string: $0.service) })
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

    private func forgetChannels() {
        (inboxes, outboxes) = ([:], [:])
    }

    private func linked(_ watch: CBPeripheral) {
        forgetChannels()
        hasWritten = false
        report(.sharesNotifications(watch.ancsAuthorized))
        keeper.connected(now: Self.now)
        work()
    }

    private func lost(_ error: (any Error)?, systemReconnects: Bool) {
        if let error { report(.note("Link lost: \(Self.describe(error))")) }
        forgetChannels()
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
        if central.state != .poweredOn { forgetChannels() }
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
        for channel in kind.channels {
            let service = CBUUID(string: channel.service)
            guard let found = peripheral.services?.first(where: { $0.uuid == service }) else {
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
            return channelFailed("Watch channel not found. \(error.map(Self.describe) ?? "")")
        }
        (inboxes[index], outboxes[index]) = (inbox, outbox)
        if inbox.isNotifying {
            openIfAll(peripheral)
        } else {
            peripheral.setNotifyValue(true, for: inbox)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard inboxes.values.contains(characteristic) else { return }
        guard characteristic.isNotifying else {
            return channelFailed("Watch channel stays closed. \(error.map(Self.describe) ?? "")")
        }
        openIfAll(peripheral)
    }

    /// The link is open once every channel of the watch notifies.
    private func openIfAll(_ peripheral: CBPeripheral) {
        guard inboxes.count == kind.channels.count, inboxes.values.allSatisfy(\.isNotifying) else { return }
        let size = peripheral.maximumWriteValueLength(for: .withoutResponse)
        report(.note("Channel open, \(size) bytes per packet"))
        keeper.channelsOpened(packetSize: size, now: Self.now)
        work()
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
