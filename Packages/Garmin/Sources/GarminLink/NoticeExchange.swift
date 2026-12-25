import Foundation
import WatchLink

/// Shows the app's own notices on the watch. The watch gets a headline only. It asks for the texts it wants to show, and
/// those go out in pieces it confirms one by one. Like `AppsExchange` it does no sending itself. Layout: the package's
/// README.
struct NoticeExchange: Sendable {
    /// What the watch's question brings about, in the order it goes out.
    struct Reply {
        /// Goes into the acknowledgement.
        var receipt: [UInt8]
        var piece: [UInt8]?
        var headline: [UInt8]?
        /// The question for the journal: numbers only.
        var outline: String
    }

    /// Its wearer can open one again later, so the newest are kept.
    private static let mostKept = 32
    private static let pieceSize = 300
    /// Seconds the watch may take to confirm a piece. After that its next question counts.
    private static let patience = 10.0

    private enum Change: UInt8 { case add = 0, replace, remove }
    private enum Question: UInt8 { case texts = 0, source = 1, oldAction = 2, action = 128 }
    private enum Text: UInt8 {
        case source = 0, title = 1, subtitle = 2, body = 3, size = 4, time = 5, refusal = 7, actions = 127, pictures = 128

        var hasLimit: Bool { [.title, .subtitle, .body, .actions].contains(self) }
    }
    private static let putAway: UInt8 = 98

    private struct Transfer {
        /// The notice, of which this holds the texts; nil for the name of its source.
        var id: UInt32?
        var bytes: [UInt8]
        var sent = 0
        var checksum: UInt16 = 0
        var since = 0.0
    }

    private var kept: [WatchNotice] = []
    private var running: Transfer?
    private var waiting: [Transfer] = []
    private var events: [NoticeEvent] = []

    mutating func takeEvents() -> [NoticeEvent] {
        defer { events.removeAll() }
        return events
    }

    mutating func heard(isWanted: Bool) { events.append(.wanted(isWanted)) }

    /// Returns the headline.
    mutating func show(_ notice: WatchNotice) -> [UInt8] {
        let known = kept.firstIndex { $0.id == notice.id }
        if let known { kept.remove(at: known) }
        kept.append(notice)
        if kept.count > Self.mostKept { kept.removeFirst() }
        return headline(known == nil ? .add : .replace, notice)
    }

    /// Takes one off the watch. Nil when it is not there.
    mutating func hide(_ id: UInt32) -> [UInt8]? {
        guard let i = kept.firstIndex(where: { $0.id == id }) else { return nil }
        return headline(.remove, kept.remove(at: i))
    }

    private func headline(_ change: Change, _ notice: WatchNotice) -> [UInt8] {
        // In the foreground, and it can be refused.
        var out: [UInt8] = [change.rawValue, 0x12, notice.kind == .text ? 12 : 0]
        out.append(UInt8(clamping: kept.count { $0.kind == notice.kind }))
        out.append(little: notice.id)
        out.append(change == .remove ? 0 : 2)  // has actions
        return out
    }

    // MARK: What the watch asks

    mutating func asked(_ reader: inout ByteReader, now: Double) throws(ByteReader.Truncated) -> Reply {
        let number = try reader.read(UInt8.self)
        switch Question(rawValue: number) {
        case .texts:
            let id = try reader.read(UInt32.self)
            var outline = "texts of \(id):"
            guard let notice = kept.first(where: { $0.id == id }) else {
                return Reply(receipt: [0, 0], outline: outline + " gone")
            }
            var out: [UInt8] = [number]
            out.append(little: id)
            var wantsSize = false
            // What follows a text we do not know cannot be read: nobody knows how long its wishes are.
            while reader.remaining > 0, let text = Text(rawValue: try reader.read()) {
                let limit = text.hasLimit ? Int(try reader.read(UInt16.self)) : 0
                if text == .actions { _ = try reader.read(UInt8.self) }
                outline += limit > 0 ? " \(text.rawValue)(\(limit))" : " \(text.rawValue)"
                if text == .size {
                    wantsSize = true  // the watch wants it last, wherever it asks for it
                } else {
                    Self.add(Self.value(of: text, in: notice, limit: limit > 0 ? limit : .max), as: text.rawValue, to: &out)
                }
            }
            if wantsSize { Self.add(Self.value(of: .size, in: notice, limit: .max), as: Text.size.rawValue, to: &out) }
            events.append(.asked(id: id))
            return Reply(receipt: [0, 0], piece: begin(Transfer(id: id, bytes: out), now: now), outline: outline)
        case .source:
            let source = Array(reader.rest().prefix { $0 != 0 })
            let name = kept.last { Array($0.source.utf8) == source }?.sourceName ?? String(decoding: source, as: UTF8.self)
            var out: [UInt8] = [number] + source + [0]
            Self.add(Array(name.utf8), as: 0, to: &out)
            return Reply(receipt: [0, 0], piece: begin(Transfer(bytes: out), now: now), outline: "name of the source")
        case .action, .oldAction:
            let id = try reader.read(UInt32.self), action = try reader.read(UInt8.self)
            let isPutAway = number == Question.action.rawValue ? action == Self.putAway : action == 1
            let gone = isPutAway ? hide(id) : nil
            if gone != nil { events.append(.dismissed(id: id)) }
            return Reply(receipt: [0, 0], headline: gone, outline: "action \(action) on \(id)")
        case nil:
            return Reply(receipt: [1, 160], outline: "question \(number)")
        }
    }

    /// Every text: its number, its length, its bytes.
    private static func add(_ value: [UInt8], as number: UInt8, to out: inout [UInt8]) {
        out.append(number)
        out.append(little: UInt16(clamping: value.count))
        out += value.prefix(Int(UInt16.max))
    }

    private static func value(of text: Text, in notice: WatchNotice, limit: Int) -> [UInt8] {
        switch text {
        case .source: Array(notice.source.utf8)
        case .title: cut(notice.title, to: limit)
        case .subtitle: cut(notice.subtitle, to: limit)
        case .body: cut(notice.text, to: limit)
        case .size: Array(String(notice.text.utf8.count).utf8)
        case .time: Array(stamp(notice.time).utf8)
        case .refusal: []
        case .actions: [1, putAway, 4, 7] + Array("Dismiss".utf8)  // one: what it does, on the left, its name
        case .pictures: Array("0".utf8)
        }
    }

    /// Never ends within a character.
    private static func cut(_ text: String, to limit: Int) -> [UInt8] {
        guard text.utf8.count > limit else { return Array(text.utf8) }
        var out: [UInt8] = []
        for character in text {
            guard out.count + character.utf8.count <= limit else { break }
            out += character.utf8
        }
        return out
    }

    /// 20261225T093000, in the phone's own time.
    private static func stamp(_ time: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: time)
        return String(format: "%04d%02d%02dT%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    // MARK: Pieces

    /// Nil when another one is on its way: this one follows it.
    private mutating func begin(_ transfer: Transfer, now: Double) -> [UInt8]? {
        if let running, now - running.since < Self.patience {
            waiting.append(transfer)
            return nil
        }
        return piece(of: transfer, now: now)
    }

    /// Whole length, checksum of all bytes up to the end of this piece, where it starts, the bytes.
    private mutating func piece(of transfer: Transfer, now: Double) -> [UInt8] {
        var transfer = transfer
        let end = min(transfer.sent + Self.pieceSize, transfer.bytes.count)
        let bytes = transfer.bytes[transfer.sent..<end]
        transfer.checksum = Checksum.of(bytes, continuing: transfer.checksum)
        var out: [UInt8] = []
        out.append(little: UInt16(clamping: transfer.bytes.count))
        out.append(little: transfer.checksum)
        out.append(little: UInt16(clamping: transfer.sent))
        (transfer.sent, transfer.since) = (end, now)
        running = transfer
        return out + bytes
    }

    /// The watch's answer to a piece. Returns the next one. What it did not take is not sent again: it asks once more if
    /// it still wants it.
    mutating func confirmed(_ isTaken: Bool, now: Double) -> [UInt8]? {
        guard let transfer = running else { return nil }
        if isTaken, transfer.sent < transfer.bytes.count { return piece(of: transfer, now: now) }
        if isTaken, let id = transfer.id { events.append(.taken(id: id)) }
        running = nil
        return waiting.isEmpty ? nil : piece(of: waiting.removeFirst(), now: now)
    }
}
