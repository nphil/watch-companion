import PretendGarmin
import Testing
import WatchLink

/// A phone's Bluetooth in software: it obeys the keeper's commands and tells it what happened.
private struct Radio {
    enum Fault { case none, noChannel, dropsAtOnce, silentWatch, refusesWishes, refusesAll, takesOnePacket }

    var keeper = LinkKeeper.test()
    var watch = PretendGarmin()
    var fault = Fault.none
    var isInRange = true
    var reconnectsByItself = true
    /// The app sleeps as soon as the phone allows: ten seconds after the radio woke it, or thirty while it asks to stay
    /// awake. From then on only a connection wakes it.
    var isInPocket = false
    private(set) var now = 0.0
    private(set) var connections: [Double] = []
    private(set) var refusals = 0
    /// The radio has no room until then.
    var isFullUntil = 0.0
    private(set) var looks = 0
    private(set) var events: [WatchEvent] = []
    private var connectAt: Double?
    private var isConnected = false
    private var wokeAt = 0.0
    private var sent = 0
    private var hasRoom: Bool { !(fault == .takesOnePacket && sent > 0) && now >= isFullUntil }
    /// The phone holds a request: a watch that comes near is found.
    var isAsked: Bool { connectAt != nil }

    mutating func switchBluetooth(on: Bool) {
        if !on { (isConnected, connectAt) = (false, nil) }
        keeper.radio(isOn: on)
    }

    mutating func leave() {
        isInRange = false
        guard isConnected else { return }
        isConnected = false
        if reconnectsByItself { connectAt = now }
        wokeAt = now
        keeper.dropped(.signal, systemReconnects: reconnectsByItself, now: now)
    }

    /// In reach for some seconds, then away again.
    mutating func passBy(_ seconds: Double) {
        isInRange = true
        run(seconds)
        leave()
    }

    /// False when there was nothing to do.
    private mutating func obey() -> Bool {
        let commands = keeper.takeCommands()
        for command in commands { obey(command) }
        return !commands.isEmpty
    }

    private mutating func obey(_ command: LinkKeeper.Command) {
        switch command {
        case .connect:
            if fault == .refusesWishes || fault == .refusesAll { refuse() } else { connectAt = now }
        case .connectPlainly:
            if fault == .refusesAll { refuse() } else { connectAt = now }
        case .openChannels:
            switch fault {
            case .noChannel: keeper.channelFailed()
            case .dropsAtOnce: lose()
            default: keeper.channelsOpened(packetSize: 147, now: now)
            }
        case .disconnect:
            connectAt = nil
            if isConnected { lose(byUs: true) }
        }
    }

    private mutating func refuse() {
        refusals += 1
        keeper.dropped(.refused, now: now)
    }

    private mutating func lose(byUs: Bool = false) {
        isConnected = false
        let again = reconnectsByItself && !byUs
        if again { connectAt = now }
        wokeAt = now
        keeper.dropped(systemReconnects: again, now: now)
    }

    mutating func run(_ seconds: Double) {
        let end = now + seconds
        while true {
            var moved = false
            while hasRoom, let packet = keeper.nextPacket(now: now) {
                moved = true
                sent += 1
                if isConnected, fault != .silentWatch { watch.receive(packet.bytes, now: now) }
            }
            if !hasRoom {
                keeper.radioIsFull(now: now)
                looks += 1
            }
            while isConnected, let packet = watch.nextPacket(now: now) {
                moved = true
                keeper.receive(Packet(packet), now: now)
            }
            events += keeper.takeEvents()
            if obey() || moved || (hasRoom && keeper.hasPacket(now: now)) { continue }
            if let at = connectAt, at <= now, isInRange {
                (connectAt, isConnected, wokeAt, sent) = (nil, true, now, 0)
                connections.append(now)
                keeper.connected(now: now)
                continue
            }
            let holds = keeper.pauseLeft(now: now) != nil
            let sleepsAt = isInPocket ? wokeAt + (holds ? 30 : 10) : .infinity
            if holds, now >= sleepsAt {
                keeper.hurry(isAsked: isAsked)
                continue
            }
            let deadline = keeper.deadline.flatMap { $0 <= sleepsAt ? $0 : holds ? sleepsAt : nil }
            let due = [deadline, isConnected ? watch.deadline : nil, isInRange ? connectAt : nil]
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

    /// 2026-12-24, 7:44 AM: two short losses, and the watch stayed away for the rest of the day. The pause before the next
    /// request was longer than the app was awake.
    @Test(arguments: [true, false])
    func comesBackAfterAnyNumberOfWeakMoments(systemReconnects: Bool) {
        var radio = connectedRadio()
        (radio.isInPocket, radio.reconnectsByItself) = (true, systemReconnects)
        radio.leave()
        for number in 1...12 {
            radio.run(600)
            #expect(radio.isAsked, "after \(number) losses the phone still looks for the watch")
            radio.passBy(3)
        }
        radio.isInRange = true
        radio.run(12)
        #expect(radio.keeper.phase == .ready, "ten seconds at most after a bad signal")
    }

    /// A few conversations that go wrong are not the end of it either, with the phone in a pocket.
    @Test func comesBackAfterAFewFailures() {
        var radio = connectedRadio()
        (radio.isInPocket, radio.reconnectsByItself, radio.fault) = (true, false, .dropsAtOnce)
        radio.leave()
        radio.isInRange = true
        radio.run(14)
        #expect(radio.connections.count == 5, "at once, then after 1, 3 and 10 seconds")
        radio.fault = .none
        radio.run(31)
        #expect(radio.keeper.phase == .ready)
    }

    /// 2026-12-24, 2:09 PM, after an update of the app: the link iOS had kept took one packet and no more, nobody called
    /// it lost, and the app waited until it was opened anew.
    @Test func startsOverWhenTheRadioTakesNothing() {
        var radio = Radio()
        radio.fault = .takesOnePacket
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(5)
        #expect(radio.keeper.phase == .introducing)
        radio.fault = .none
        radio.isFullUntil = 9
        radio.run(5)
        #expect(radio.keeper.phase == .ready && radio.connections.count == 1, "a few seconds are nothing")

        radio.fault = .takesOnePacket
        radio.leave()
        radio.isInRange = true
        radio.run(12)
        #expect(radio.events.contains(.failed(.blocked)))
        radio.fault = .none
        radio.run(12)
        #expect(radio.keeper.phase == .ready)
        #expect(radio.looks < 200, "it does not spin: \(radio.looks) looks")
    }

    /// Asleep in between, one look an hour says nothing about the radio.
    @Test func sleepIsNoStuckRadio() {
        var keeper = LinkKeeper.test()
        keeper.start()
        keeper.radio(isOn: true)
        keeper.connected(now: 0)
        keeper.channelsOpened(packetSize: 147, now: 0)
        _ = keeper.takeCommands()
        for hour in 1...30 { keeper.radioIsFull(now: Double(hour) * 3600) }
        #expect(keeper.takeCommands().isEmpty)
    }

    @Test func asksAgainWhenTheRequestGotLost() {
        var keeper = LinkKeeper.test()
        keeper.start()
        keeper.hurry(isAsked: false)
        #expect(keeper.takeCommands().isEmpty, "Bluetooth is off")
        keeper.radio(isOn: true)
        #expect(keeper.takeCommands() == [.connect])
        keeper.hurry(isAsked: true)
        #expect(keeper.takeCommands().isEmpty)
        keeper.hurry(isAsked: false)
        #expect(keeper.takeCommands() == [.connect])
        keeper.connected(now: 0)
        _ = keeper.takeCommands()
        keeper.hurry(isAsked: false)
        #expect(keeper.takeCommands().isEmpty, "it is there")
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

    @Test func asksPlainlyAfterARefusal() {
        var radio = Radio()
        radio.fault = .refusesWishes
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(60)
        #expect(radio.keeper.phase == .ready && radio.refusals == 1)
    }

    @Test func neverHurriesWhileEverythingIsRefused() {
        var radio = Radio()
        radio.fault = .refusesAll
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(24 * 3600)
        #expect(radio.refusals < 160, "\(radio.refusals) in a day")
        #expect(radio.refusals > 100, "but it never gives up")
        radio.fault = .none
        radio.run(700)
        #expect(radio.keeper.phase == .ready)
    }

    @Test func forgetsAWaitingRequestWhenToldTo() {
        var radio = Radio()
        radio.fault = .refusesAll
        radio.keeper.start()
        radio.switchBluetooth(on: true)
        radio.run(5)
        radio.keeper.stop()
        #expect(radio.keeper.phase == .idle && radio.keeper.deadline == nil)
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
        var keeper = LinkKeeper.test()
        keeper.start()
        keeper.radio(isOn: true)
        #expect(keeper.takeCommands() == [.connect])
        keeper.connected(now: 0)
        keeper.connected(now: 0)
        #expect(keeper.takeCommands().first == .openChannels)
        keeper.channelsOpened(packetSize: 147, now: 1)
        #expect(keeper.phase == .introducing)
        #expect(keeper.hasPacket(now: 1))
    }
}
