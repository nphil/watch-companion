import GarminLink
import PretendGarmin
import WatchLink

/// Repeatable chance: the same seed gives the same faults.
struct Dice: RandomNumberGenerator {
    var state: UInt64

    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }
}

/// Carries packets between the two sides on a simulated clock, and loses or doubles some of them.
struct Wire {
    var lost = 0.0
    var doubled = 0.0
    var dice: Dice
    private(set) var now = 0.0

    init(lost: Double = 0, doubled: Double = 0, seed: UInt64 = 1) {
        (self.lost, self.doubled, dice) = (lost, doubled, Dice(seed))
    }

    /// How often a packet arrives. The control channel has no numbers of its own; Bluetooth itself keeps it safe.
    mutating func arrivals(of packet: [UInt8]) -> Int {
        if packet.first == 0 { return 1 }
        if Double.random(in: 0..<1, using: &dice) < lost { return 0 }
        return Double.random(in: 0..<1, using: &dice) < doubled ? 2 : 1
    }

    /// Runs until both sides are quiet or the time is up. Returns everything the connection reported.
    mutating func run(_ phone: inout GarminConversation, _ watch: inout PretendGarmin, seconds: Double,
                      react: (inout GarminConversation, WatchEvent, Double) -> Void = { _, _, _ in }) -> [WatchEvent] {
        let end = now + seconds
        var events: [WatchEvent] = []
        while true {
            var moved = false
            while let packet = phone.nextPacket(now: now) {
                moved = true
                guard packet.channel == 0 else {
                    watch.messages.receive(packet.bytes)
                    continue
                }
                for _ in 0..<arrivals(of: packet.bytes) { watch.receive(packet.bytes, now: now) }
            }
            while let packet = watch.messages.nextPacket() {
                moved = true
                phone.receive(Packet(channel: 1, packet), now: now)
            }
            while let packet = watch.nextPacket(now: now) {
                moved = true
                for _ in 0..<arrivals(of: packet) { phone.receive(Packet(packet), now: now) }
            }
            let new = phone.takeEvents()
            for event in new { react(&phone, event, now) }
            events += new
            if moved || !new.isEmpty { continue }
            guard let next = [phone.deadline, watch.deadline].compactMap(\.self).min(), next <= end else {
                now = end
                return events
            }
            now = max(next, now)
        }
    }
}

extension Phone {
    static let test = Phone(name: "iPhone", maker: "Apple", model: "iPhone", locale: "en_US")
}

extension LinkKeeper {
    /// A keeper for a Garmin watch.
    static func test() -> LinkKeeper {
        LinkKeeper(phone: .test) { GarminConversation(phone: $0, options: $1, resuming: $2) }
    }
}
