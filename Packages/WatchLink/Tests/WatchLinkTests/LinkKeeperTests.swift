import PretendWatch
import Testing
@testable import WatchLink

/// A phone's Bluetooth in software: it obeys the keeper's commands and tells it what happened.
private struct Radio {
    enum Fault { case none, noChannel, dropsAtOnce, silentWatch }

    var keeper = LinkKeeper(phone: .test)
    var watch = PretendWatch()
    var fault = Fault.none
    var isInRange = true
    var reconnectsByItself = true
    private(set) var now = 0.0
    private(set) var connections: [Double] = []
    private(set) var events: [WatchEvent] = []
    private var connectAt: Double?
    private var isConnected = false

    mutating func switchBluetooth(on: Bool) {
        if !on { (isConnected, connectAt) = (false, nil) }
        keeper.radio(isOn: on)
    }

    mutating func leave() {
        isInRange = false
        guard isConnected else { return }
        isConnected = false
        if reconnectsByItself { connectAt = now }
        keeper.dropped(systemReconnects: reconnectsByItself, now: now)
    }

    /// False when there was nothing to do.
    private mutating func obey() -> Bool {
        let commands = keeper.takeCommands()
        for command in commands { obey(command) }
        return !commands.isEmpty
    }

    private mutating func obey(_ command: LinkKeeper.Command) {
        switch command {
        case .connect(let delay):
            connectAt = now + delay
        case .openChannel:
            switch fault {
            case .noChannel: keeper.channelFailed()
            case .dropsAtOnce: lose()
            case .none, .silentWatch: keeper.channelOpened(packetSize: 147, now: now)
            }
        case .disconnect:
            connectAt = nil
            if isConnected { lose(byUs: true) }
        }
    }

    private mutating func lose(byUs: Bool = false) {
        isConnected = false
        let again = reconnectsByItself && !byUs
        if again { connectAt = now }
        keeper.dropped(systemReconnects: again, now: now)
    }

    mutating func run(_ seconds: Double) {
        let end = now + seconds
        while true {
            var moved = false
            while let packet = keeper.nextPacket(now: now) {
                moved = true
                if isConnected, fault != .silentWatch { watch.receive(packet, now: now) }
            }
            while isConnected, let packet = watch.nextPacket(now: now) {
                moved = true
                keeper.receive(packet, now: now)
            }
            events += keeper.takeEvents()
            if obey() || moved || keeper.hasPacket(now: now) { continue }
            if let at = connectAt, at <= now, isInRange {
                (connectAt, isConnected) = (nil, true)
                connections.append(now)
                keeper.connected(now: now)
                continue
            }
            let due = [keeper.deadline, isConnected ? watch.deadline : nil, isInRange ? connectAt : nil]
            guard let next = due.compactMap(\.self).filter({ $0 > now }).min(), next <= end else {
                now = end
                return
            }
            now = next
        }
    }
}

struct LinkKeeperTests {
    private func connectedRadio() -> Radio {
        var radio = Radio()
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(60)
        return radio
    }

    @Test func connectsOnceAndRests() {
        let radio = connectedRadio()
        #expect(radio.keeper.phase == .ready)
        #expect(radio.connections == [0])
        #expect(radio.keeper.deadline == nil, "nothing wakes the phone while the link is idle")
    }

    @Test(arguments: [true, false])
    func comesBackWhenTheWatchReturns(systemReconnects: Bool) {
        var radio = connectedRadio()
        radio.reconnectsByItself = systemReconnects
        radio.leave()
        radio.run(3600)
        #expect(radio.keeper.phase == .connecting && radio.keeper.deadline == nil)
        radio.isInRange = true
        radio.run(5)
        #expect(radio.keeper.phase == .ready)
        #expect(radio.connections.count == 2)
    }

    @Test func comesBackAfterAirplaneMode() {
        var radio = connectedRadio()
        radio.switchBluetooth(on: false)
        radio.run(600)
        #expect(radio.keeper.phase == .radioOff)
        #expect(radio.connections.count == 1)
        radio.switchBluetooth(on: true)
        radio.run(5)
        #expect(radio.keeper.phase == .ready)
    }

    /// A broken pairing must not make the phone and the watch reconnect all day.
    @Test(arguments: [Radio.Fault.noChannel, .dropsAtOnce, .silentWatch], [true, false])
    fileprivate func slowsDownWhenItKeepsFailing(fault: Radio.Fault, systemReconnects: Bool) {
        var radio = Radio()
        (radio.fault, radio.reconnectsByItself) = (fault, systemReconnects)
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(24 * 3600)
        #expect(radio.connections.count < 160, "\(radio.connections.count) in a day")
        #expect(radio.connections.count > 100, "but it never gives up")

        radio.fault = .none
        radio.run(700)
        #expect(radio.keeper.phase == .ready)
        radio.leave()
        radio.isInRange = true
        let before = radio.now
        radio.run(5)
        #expect(radio.connections.last == before, "quick again after a good conversation")
    }

    @Test func startsOverWhenTheWatchEndsTheConversation() {
        var radio = connectedRadio()
        radio.watch.closeConversation()
        radio.run(5)
        #expect(radio.events.contains(.failed(.closedByWatch)))
        #expect(radio.keeper.phase == .ready)
        #expect(radio.connections.count == 2)
    }

    @Test func letsGoOnRequest() {
        var radio = connectedRadio()
        radio.keeper.stop()
        radio.run(600)
        #expect(radio.keeper.phase == .idle)
        #expect(radio.connections.count == 1)
        radio.keeper.start()
        radio.run(5)
        #expect(radio.keeper.phase == .ready)
    }

    @Test func startsOverOnRequestWhateverItIsDoing() {
        var radio = connectedRadio()
        radio.keeper.restart()
        radio.run(5)
        #expect(radio.keeper.phase == .ready && radio.connections.count == 2)
        radio.leave()
        radio.keeper.restart()
        radio.run(5)
        #expect(radio.keeper.phase == .connecting)
        radio.isInRange = true
        radio.run(5)
        #expect(radio.keeper.phase == .ready && radio.connections.count == 3)
    }

    @Test func picksUpALinkThatOutlivedTheApp() {
        var keeper = LinkKeeper(phone: .test)
        keeper.start()
        keeper.radio(isOn: true)
        #expect(keeper.takeCommands() == [.connect(after: 0)])
        keeper.connected(now: 0)
        keeper.connected(now: 0)
        #expect(keeper.takeCommands().first == .openChannel)
        keeper.channelOpened(packetSize: 147, now: 1)
        #expect(keeper.phase == .introducing)
        #expect(keeper.hasPacket(now: 1))
    }
}
