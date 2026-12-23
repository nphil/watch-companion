import Foundation

/// A file as the watch lists it.
public struct WatchFile: Hashable, Sendable {
    /// The watch's own type numbers: 128 is a FIT file, and the second number says what is in it.
    public struct Kind: Hashable, Sendable {
        public var type: UInt8
        public var subtype: UInt8

        public init(type: UInt8, subtype: UInt8) {
            self.type = type
            self.subtype = subtype
        }

        public static func fit(_ subtype: UInt8) -> Kind { Kind(type: 128, subtype: subtype) }

        public static let activity = fit(4)
        public static let monitoring = fit(32)
        public static let changes = fit(41)
        public static let metrics = fit(44)
        public static let sleep = fit(49)
        public static let device = fit(58)
        public static let heartRateVariability = fit(68)
    }

    public var index: UInt16
    public var kind: Kind
    public var number: UInt16
    public var size: Int
    /// In the watch's time, see `PhoneTime.date`.
    public var stamp: UInt32
    /// Some app fetched it before.
    public var isSynced: Bool

    public init(index: UInt16, kind: Kind, number: UInt16, size: Int, stamp: UInt32, isSynced: Bool = false) {
        self.index = index
        self.kind = kind
        self.number = number
        self.size = size
        self.stamp = stamp
        self.isSynced = isSynced
    }

    public var date: Date { PhoneTime.date(stamp) }

    package static let list = WatchFile(index: 0, kind: Kind(type: 0, subtype: 0), number: 0, size: 0, stamp: 0)
    package static let syncedFlag: UInt8 = 0x10

    /// The watch's list: 16 bytes per file, after a first entry that describes the list itself.
    package static func files(in list: [UInt8]) -> [WatchFile] {
        var reader = ByteReader(list.dropFirst(16))
        var files: [WatchFile] = []
        while reader.remaining >= 16 {
            guard let index = try? reader.read(UInt16.self), let type = try? reader.read(UInt8.self),
                  let subtype = try? reader.read(UInt8.self), let number = try? reader.read(UInt16.self),
                  (try? reader.read(UInt8.self)) != nil, let flags = try? reader.read(UInt8.self),
                  let size = try? reader.read(UInt32.self), let stamp = try? reader.read(UInt32.self) else { break }
            files.append(WatchFile(index: index, kind: Kind(type: type, subtype: subtype), number: number,
                                   size: Int(size), stamp: stamp, isSynced: flags & syncedFlag != 0))
        }
        return files
    }
}

/// What to do with a file on the watch.
public enum FileWish: Sendable {
    case fetch
    /// It is safely stored here already.
    case have
    case ignore
}

public enum SyncEvent: Equatable, Sendable {
    /// What will be fetched.
    case started([WatchFile])
    case progress(WatchFile, bytes: Int)
    /// Complete and with the right checksum. Nothing more comes until `WatchConnection.stored` is called.
    case received(WatchFile, [UInt8])
    /// The watch would not hand it over; the rest goes on.
    case skipped(WatchFile)
    case finished
    /// The watch stopped answering. What was received is safe, the next sync does the rest.
    case failed
}

/// Fetches files one after the other: the list first, then each wanted file, piece by piece.
///
/// Every piece carries the checksum of everything up to its end, so a complete file is a correct file.
package struct FileSync: Sendable {
    package struct Partial: Equatable, Sendable {
        var file: WatchFile
        var bytes: [UInt8] = []
        var checksum: UInt16 = 0
        var size: Int?
    }

    package enum Step: Equatable {
        case ask([UInt8])
        /// The answer to a piece: 0 is fine, anything else is a complaint. Then where to go on.
        case acknowledge(status: UInt8, next: Int)
        case mark(WatchFile)
        case report(SyncEvent)
        case done(isComplete: Bool)
    }

    private static let patience = 30.0
    private static let offsetMismatch: UInt8 = 4
    private static let abort: UInt8 = 2

    private let wish: @Sendable (WatchFile) -> FileWish
    private let marksSynced: Bool
    private var waiting: [WatchFile] = []
    private var isStoring = false
    private var current: Partial?
    private var resumable: Partial?
    package private(set) var deadline: Double?

    package init(resuming partial: Partial?, marksSynced: Bool, wish: @escaping @Sendable (WatchFile) -> FileWish) {
        self.wish = wish
        self.marksSynced = marksSynced
        resumable = partial.flatMap { $0.bytes.isEmpty ? nil : $0 }
    }

    /// The file under way. Hand it to the next conversation to go on in the middle.
    package var unfinished: Partial? { current.flatMap { $0.file == .list ? nil : $0 } ?? resumable }

    package mutating func start(now: Double) -> [Step] {
        [begin(Partial(file: .list), now: now)]
    }

    /// The watch's answer to a request for a file.
    package mutating func opened(_ reader: inout ByteReader, now: Double) throws(ByteReader.Truncated) -> [Step] {
        guard let partial = current, partial.size == nil else { return [] }
        let status = try reader.read(UInt8.self), size = Int(try reader.read(UInt32.self))
        guard status == 0, size >= partial.bytes.count else {
            if !partial.bytes.isEmpty { return [begin(Partial(file: partial.file), now: now)] }  // from the beginning then
            return partial.file == .list ? Self.failure : [.report(.skipped(partial.file))] + next(now: now)
        }
        current?.size = size
        deadline = now + Self.patience
        return size == partial.bytes.count ? complete(now: now) : []
    }

    package static let failure: [Step] = [.report(.failed), .done(isComplete: false)]

    package mutating func piece(_ reader: inout ByteReader, now: Double) throws(ByteReader.Truncated) -> [Step] {
        _ = try reader.read(UInt8.self)
        let checksum = try reader.read(UInt16.self), offset = Int(try reader.read(UInt32.self))
        // Field by field: a second reference to the bytes would make every piece copy the whole file.
        guard let file = current?.file, let size = current?.size, let have = current?.bytes.count, !isStoring else {
            return [.acknowledge(status: Self.abort, next: 0)]
        }
        guard offset == have else {
            return [.acknowledge(status: offset < have ? 0 : Self.offsetMismatch, next: have)]
        }
        let data = reader.rest(), count = offset + data.count
        guard count <= size, Checksum.of(data, continuing: current?.checksum ?? 0) == checksum else {
            return [.acknowledge(status: Self.abort, next: offset), .report(.skipped(file))] + next(now: now)
        }
        current?.bytes += data
        current?.checksum = checksum
        deadline = now + Self.patience
        var steps = [Step.acknowledge(status: 0, next: count)]
        if file != .list { steps.append(.report(.progress(file, bytes: count))) }
        return count == size ? steps + complete(now: now) : steps
    }

    /// The app has the file on disk, or could not keep it.
    package mutating func stored(_ isSafe: Bool, now: Double) -> [Step] {
        guard isStoring, let file = current?.file else { return [] }
        isStoring = false
        return (isSafe && marksSynced ? [.mark(file)] : []) + next(now: now)
    }

    // MARK: Inside

    private mutating func begin(_ partial: Partial, now: Double) -> Step {
        current = partial
        deadline = now + Self.patience
        var request: [UInt8] = []
        request.append(little: partial.file.index)
        request.append(little: UInt32(partial.bytes.count))
        request.append(partial.bytes.isEmpty ? 1 : 0)  // new, or go on
        request.append(little: partial.checksum)
        request.append(little: UInt32(0))  // everything
        request.append(0)
        return .ask(request)
    }

    private mutating func complete(now: Double) -> [Step] {
        guard let partial = current else { return [] }
        guard partial.file == .list else {
            (isStoring, deadline) = (true, nil)
            return [.report(.received(partial.file, partial.bytes))]
        }
        var steps: [Step] = []
        for file in WatchFile.files(in: partial.bytes) {
            switch wish(file) {
            case .fetch: waiting.append(file)
            case .have where marksSynced && !file.isSynced: steps.append(.mark(file))
            case .have, .ignore: break
            }
        }
        return steps + [.report(.started(waiting))] + next(now: now)
    }

    private mutating func next(now: Double) -> [Step] {
        (current, deadline) = (nil, nil)
        guard !waiting.isEmpty else { return [.report(.finished), .done(isComplete: true)] }
        var partial = Partial(file: waiting.removeFirst())
        if let resumable, resumable.file == partial.file {
            (partial.bytes, partial.checksum) = (resumable.bytes, resumable.checksum)
            self.resumable = nil
        }
        return [begin(partial, now: now)]
    }
}
