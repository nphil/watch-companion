import WatchLink

/// Sends one file to the watch: asks for a place, then where to start, then piece by piece. Every piece carries the
/// checksum of everything up to its end, and the watch says after each where to go on. Apps, routes and
/// workouts go this way.
struct FileUpload: Sendable {
    typealias Step = (kind: Message.Kind, payload: [UInt8])

    /// As large as the pieces in which the watch sends its own files.
    static let pieceSize = 3969
    /// Longer than the channel below takes to give a silent watch up.
    private static let patience = 60.0
    /// Complaints in a row about pieces.
    private static let mostComplaints = 5

    private enum Stage { case asking, starting, sending, done }

    let bytes: [UInt8]
    private var stage = Stage.asking
    private var checksum: (upTo: Int, value: UInt16) = (0, 0)
    private var complaints = 0
    private(set) var arrived = 0
    private(set) var failure: InstallFailure?
    private(set) var deadline: Double?
    /// The watch's last answer: its status, or when it turned the message itself down its verdict.
    private(set) var status = (code: 0, isOutright: false)

    /// How far it got, for the one who tells why it failed.
    var step: SendFailure.Step {
        switch stage {
        case .asking: .place
        case .starting: .start
        case .sending, .done: .piece
        }
    }

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var isDone: Bool { stage == .done }

    /// `number` is any that no other file has.
    mutating func start(as file: WatchFile.Kind, number: UInt64, now: Double) -> Step {
        deadline = now + Self.patience
        var payload: [UInt8] = []
        payload.append(little: UInt32(bytes.count))
        payload += [file.type, file.subtype, 0, 0, 0, 0, 0xFF, 0xFF, 0, 0]  // any index and number, no path
        payload.append(little: number)
        return (.createFile, payload)
    }

    /// The watch's answer to a step. Nil: nothing to send, see `isDone` and `failure`.
    mutating func answered(_ kind: Message.Kind, _ verdict: UInt8, _ reader: inout ByteReader,
                           now: Double) throws(ByteReader.Truncated) -> Step? {
        guard failure == nil, stage != .done else { return nil }
        guard verdict == Verdict.ok.rawValue else {
            status = (Int(verdict), true)
            return fail(.refused)
        }
        deadline = now + Self.patience
        switch (stage, kind) {
        case (.asking, .createFile):
            status = (Int(try reader.read(UInt8.self)), false)
            switch status.code {
            case 0: break
            case 2, 5: return fail(.noRoom)
            case 4: return fail(.noPlace)
            default: return fail(.refused)
            }
            stage = .starting
            var payload: [UInt8] = []
            payload.append(little: try reader.read(UInt16.self))  // the place it got
            payload.append(little: UInt32(bytes.count))
            payload.append(little: UInt32(0))
            payload.append(little: UInt16(0))
            return (.upload, payload)
        case (.starting, .upload):
            let code = try reader.read(UInt8.self), offset = Int(try reader.read(UInt32.self))
            status = (Int(code), false)
            guard code == 0 else { return fail(code == 3 ? .noRoom : .refused) }
            stage = .sending
            return piece(from: offset)
        case (.sending, .fileData):
            let code = try reader.read(UInt8.self), offset = Int(try reader.read(UInt32.self))
            status = (Int(code), false)
            switch code {
            case 0: complaints = 0
            case 1, 3, 4: complaints += 1  // again, or from somewhere else
            default: return fail(.refused)
            }
            guard complaints <= Self.mostComplaints else { return fail(.refused) }
            return piece(from: offset)
        default:
            return nil
        }
    }

    mutating func expire(now: Double) {
        if let end = deadline, end <= now, !isDone, failure == nil { _ = fail(.interrupted) }
    }

    private mutating func piece(from start: Int) -> Step? {
        guard start <= bytes.count else { return fail(.refused) }
        arrived = max(arrived, start)
        guard start < bytes.count else {
            (stage, deadline) = (.done, nil)
            return nil
        }
        if checksum.upTo != start { checksum = (start, Checksum.of(bytes[..<start])) }
        let end = min(start + Self.pieceSize, bytes.count)
        checksum = (end, Checksum.of(bytes[start..<end], continuing: checksum.value))
        var payload: [UInt8] = [0]
        payload.reserveCapacity(end - start + 7)
        payload.append(little: checksum.value)
        payload.append(little: UInt32(start))
        return (.fileData, payload + bytes[start..<end])
    }

    private mutating func fail(_ failure: InstallFailure) -> Step? {
        (self.failure, deadline) = (failure, nil)
        return nil
    }
}
