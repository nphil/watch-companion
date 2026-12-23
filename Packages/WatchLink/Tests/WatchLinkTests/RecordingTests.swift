import Foundation
import Testing
@testable import WatchLink

/// Runs our code against the real watch's recorded conversations. The recordings hold personal data, so they stay
/// outside this repository (`captures/` in the notes repository, next to it); without them these tests are skipped.
struct RecordingTests {
    static let folder = URL(filePath: #filePath).appending(path: "../../../../../../captures").standardizedFileURL
    static let recordings: [(file: String, connection: Int, messages: Int)] = [
        ("01-pair-and-first-sync.btsnoop", 6, 143),
        ("02-pair-sync-switch-reconnect.btsnoop", 20, 77),
    ]
    static let isPresent = FileManager.default.fileExists(atPath: folder.appending(path: recordings[0].file).path)

    /// The packets of one connection, watch and phone, as they were on the air.
    static func packets(_ file: String, _ connection: Int) throws -> [(fromWatch: Bool, bytes: [UInt8])] {
        let data = [UInt8](try Data(contentsOf: folder.appending(path: file)))
        func big(_ at: Int) -> Int { data[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        func little(_ at: Int) -> Int { Int(data[at]) | Int(data[at + 1]) << 8 }
        var out: [(Bool, [UInt8])] = [], partial: [Bool: (want: Int, channel: Int, bytes: [UInt8])] = [:], at = 16
        while at + 24 <= data.count {
            let size = big(at + 4), fromWatch = big(at + 8) & 1 == 1, start = at + 24
            at = start + size
            guard size > 5, data[start] == 2, little(start + 1) & 0xFFF == connection else { continue }
            let body = data[(start + 5)..<at]
            if little(start + 1) >> 12 & 3 == 1 {
                partial[fromWatch]?.bytes += body
            } else if body.count >= 4 {
                partial[fromWatch] = (little(start + 5), little(start + 7), Array(body.dropFirst(4)))
            }
            guard let whole = partial[fromWatch], whole.bytes.count >= whole.want else { continue }
            partial[fromWatch] = nil
            if whole.channel == 4, whole.bytes.count > 3, [0x12, 0x1B, 0x1D, 0x52].contains(whole.bytes[0]) {
                out.append((fromWatch, Array(whole.bytes[3..<whole.want])))
            }
        }
        return out
    }

    @Test(.enabled(if: isPresent), arguments: recordings)
    func readsEveryRecordedMessage(file: String, connection: Int, messages: Int) throws {
        var channels: [Bool: (ReliableChannel, FrameDecoder)] = [:], good = 0, bad = 0
        for (fromWatch, bytes) in try Self.packets(file, connection) where bytes[0] & 0x80 != 0 {
            var (channel, decoder) = channels[fromWatch]
                ?? (ReliableChannel(handle: bytes[0] >> 4 & 7, packetSize: 147), FrameDecoder())
            if let data = channel.receive(bytes, now: 0) {
                decoder.feed(data) { (try? Message(frame: $0)) == nil ? (bad += 1) : (good += 1) }
            }
            channels[fromWatch] = (channel, decoder)
        }
        #expect(bad == 0)
        #expect(good == messages)
    }

    /// The first recording holds a sync: our code must fetch the same files, and they must be whole.
    @Test(.enabled(if: isPresent))
    func fetchesTheRecordedFiles() throws {
        let events = try Self.replay("01-pair-and-first-sync.btsnoop", 6)
        let files = events.compactMap { if case .sync(.received(let file, let bytes)) = $0 { (file, bytes) } else { nil } }
        #expect(files.map(\.0.kind) == [.monitoring, .metrics, .metrics, .changes, .device])
        #expect(files.map(\.0.size) == [8637, 480, 417, 547, 2453])
        for (file, bytes) in files {
            #expect(bytes.count == file.size)
            #expect(Array(bytes[8..<12]) == Array(".FIT".utf8))
            #expect(Checksum.of(bytes) == 0, "a FIT file with its own checksum adds up to zero")
        }
        #expect(events.contains(.sync(.finished)))
    }

    @Test(.enabled(if: isPresent), arguments: recordings)
    func holdsTheRecordedConversation(file: String, connection: Int, messages: Int) throws {
        let events = try Self.replay(file, connection)
        #expect(!events.contains { if case .failed = $0 { true } else { false } })
        #expect(events.contains(.ready))
        #expect(events.contains(.battery(Battery(percent: 100))))
        let identity = events.compactMap { if case .identified(let watch) = $0 { watch } else { nil } }.first
        #expect(identity?.product == 4585 && identity?.firmware == 1225 && identity?.model == "45SOL")

        let heard = events.compactMap { if case .heard(let message) = $0, message.kind != .answer { message } else { nil } }
        let answers = events.compactMap { if case .said(let message) = $0, message.kind == .answer { message } else { nil } }
        for kind in Set(heard.map(\.kind)) {
            let asked = heard.count { $0.kind == kind }
            let answered = answers.count { UInt16($0.payload[0]) | UInt16($0.payload[1]) << 8 == kind.rawValue }
            #expect(answered >= asked, "\(kind) left unanswered")
        }
    }

    /// Plays the watch's recorded side to our code. Its packet numbers are redone, because we send different packets.
    private static func replay(_ file: String, _ connection: Int) throws -> [WatchEvent] {
        var options = WatchConnection.Options()
        options.isTracing = true
        var phone = WatchConnection(phone: .test, options: options)
        phone.open(packetSize: 147, now: 0)
        var watch: ReliableChannel?, events: [WatchEvent] = [], now = 0.0
        for (fromWatch, bytes) in try packets(file, connection) where fromWatch {
            now += 0.01
            if bytes[0] == 0 {
                phone.receive(bytes, now: now)
                if bytes[1] == 1 { watch = ReliableChannel(handle: bytes[13], packetSize: 200) }
            } else if bytes.count > 2 {
                watch?.send(Array(bytes[2...]))
            }
            while true {
                let toWatch = phone.nextPacket(now: now), toPhone = watch?.nextPacket(now: now)
                if let toWatch, toWatch[0] != 0 { _ = watch?.receive(toWatch, now: now) }
                if let toPhone { phone.receive(toPhone, now: now) }
                if toWatch == nil && toPhone == nil { break }
            }
            for event in phone.takeEvents() {
                events.append(event)
                switch event {
                case .ready: phone.startSync(marksSynced: false, wish: { _ in .fetch }, now: now)
                case .sync(.received): phone.stored(true, now: now)
                default: break
                }
            }
        }
        return events
    }
}
