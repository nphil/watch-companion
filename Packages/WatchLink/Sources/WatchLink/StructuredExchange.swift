/// Carries structured messages, which can be longer than one message of the conversation, in numbered pieces.
package struct StructuredExchange: Sendable {
    private static let pieceSize = 375
    /// Enough for every reply seen; a longer one is damage.
    private static let limit = 1 << 20

    package enum Outcome: UInt8 {
        case kept = 0, unknown = 100, unreadable = 200
    }

    package struct Piece {
        package let kind: Message.Kind
        package let id: UInt16
        package let offset: Int
        package let total: Int
        package let bytes: ArraySlice<UInt8>

        package init(_ kind: Message.Kind, _ reader: inout ByteReader) throws(ByteReader.Truncated) {
            self.kind = kind
            id = try reader.read()
            offset = Int(try reader.read(UInt32.self))
            total = Int(try reader.read(UInt32.self))
            bytes = try reader.take(Int(try reader.read(UInt32.self)))
        }

        /// What goes into the answer: which piece, was it kept, and why not.
        package func receipt(_ outcome: Outcome) -> [UInt8] {
            var out: [UInt8] = []
            out.append(little: id)
            out.append(little: UInt32(offset))
            out += [outcome == .kept ? 0 : 1, outcome.rawValue]
            return out
        }
    }

    package struct Receipt {
        package let id: UInt16
        package let offset: Int
        package let isKept: Bool

        package init(_ reader: inout ByteReader) throws(ByteReader.Truncated) {
            id = try reader.read()
            offset = Int(try reader.read(UInt32.self))
            isKept = try reader.read(UInt8.self) == 0
        }
    }

    private struct Key: Hashable { let kind: Message.Kind, id: UInt16 }

    private var lastID: UInt16 = 0
    private var incoming: [Key: [UInt8]] = [:]
    private var outgoing: [Key: [UInt8]] = [:]

    package init() {}

    /// The first piece to send. Without `answering` it is a request with a new number.
    package mutating func begin(_ bytes: [UInt8],
                                answering id: UInt16? = nil) -> (kind: Message.Kind, payload: [UInt8]) {
        let kind: Message.Kind = id == nil ? .structuredRequest : .structuredReply
        if id == nil { lastID = lastID == .max ? 1 : lastID + 1 }
        let id = id ?? lastID
        if bytes.count > Self.pieceSize { outgoing[Key(kind: kind, id: id)] = bytes }
        return (kind, Self.payload(id, bytes, from: 0))
    }

    /// The next piece once the watch kept the one before it.
    package mutating func nextPiece(of kind: Message.Kind, after receipt: Receipt) -> [UInt8]? {
        let key = Key(kind: kind, id: receipt.id)
        guard let bytes = outgoing[key] else { return nil }
        let start = receipt.offset + Self.pieceSize
        guard receipt.isKept, start < bytes.count else {
            outgoing[key] = nil
            return nil
        }
        return Self.payload(receipt.id, bytes, from: start)
    }

    /// The whole message once its last piece arrived.
    package mutating func collect(_ piece: Piece) -> [UInt8]? {
        if piece.offset == 0, piece.bytes.count == piece.total { return Array(piece.bytes) }
        let key = Key(kind: piece.kind, id: piece.id)
        var whole = piece.offset == 0 ? [] : incoming[key] ?? []
        if piece.offset == whole.count, piece.total <= Self.limit { whole += piece.bytes }
        incoming[key] = whole.count < piece.total ? whole : nil
        return whole.count >= piece.total ? whole : nil
    }

    private static func payload(_ id: UInt16, _ bytes: [UInt8], from start: Int) -> [UInt8] {
        let piece = bytes[start..<min(start + pieceSize, bytes.count)]
        var out: [UInt8] = []
        out.reserveCapacity(piece.count + 14)
        out.append(little: id)
        out.append(little: UInt32(start))
        out.append(little: UInt32(bytes.count))
        out.append(little: UInt32(piece.count))
        return out + piece
    }
}
