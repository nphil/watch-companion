import Foundation
import WatchLink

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
        /// What the watch wrote down about an app that ended with an error, and about a restart it was forced into.
        public static let appFault = Kind(type: 255, subtype: 244)
        public static let restart = Kind(type: 255, subtype: 245)

        /// The watch begins one with nearly every sync, and lists only so many health files that nobody has marked as
        /// fetched: 75 on the real watch, on 23 December 2026. It goes on writing newer ones, but hides them. The other
        /// kinds, activities above all, stay unmarked: the maker's own app would still get those.
        var pilesUp: Bool { self == .monitoring || self == .device || self == .metrics }
        var isData: Bool { type == 128 }
        var isFault: Bool { self == .appFault || self == .restart }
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

    /// The file as the app knows it. The name stays while the file grows: that needs no index, which may move.
    public var piece: WatchPiece {
        WatchPiece(name: "\(kind.type)-\(kind.subtype)-\(stamp)-\(number).\(kind.isData ? "fit" : "log")", size: size,
                   date: PhoneTime.date(stamp), isSynced: isSynced, isFault: kind.isFault)
    }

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

/// Fetches files one after the other: the list first, then each wanted file, piece by piece. Where it marks files, it then
/// marks those stored before that nobody has marked yet, and looks at the list once more for what they had hidden.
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
    /// So many files stored before are marked in one sync, one after the other: about five seconds.
    package static let mostOld = 60
    private static let offsetMismatch: UInt8 = 4
    private static let abort: UInt8 = 2

    private let wish: @Sendable (WatchFile) -> PieceWish
    private let marksSynced: Bool
    private var waiting: [WatchFile] = []
    /// Stored before and not marked, and how many of them were marked in this sync.
    private var old: [WatchFile] = []
    private var marked = 0
    private var isMarking = false
    private var hasLookedAgain = false
    private var isStoring = false
    private var current: Partial?
    private var resumable: Partial?
    package private(set) var deadline: Double?

    package init(resuming partial: Partial?, marksSynced: Bool, wish: @escaping @Sendable (WatchFile) -> PieceWish) {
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
            return partial.file == .list ? Self.failure : [.report(.skipped(partial.file.piece))] + next(now: now)
        }
        current?.size = size
        deadline = now + Self.patience
        return size == partial.bytes.count ? complete(now: now) : []
    }

    package static let failure: [Step] = [.report(.failed), .done(isComplete: false)]

    /// The watch said nothing for too long.
    package mutating func expired(now: Double) -> [Step] {
        guard isMarking else { return Self.failure }
        old = []  // everything is fetched, and marking has time
        return next(now: now)
    }

    /// The watch's answer to a mark, whatever it says: the next one.
    package mutating func answeredMark(now: Double) -> [Step] {
        guard isMarking else { return [] }
        marked += 1
        return next(now: now)
    }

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
            return [.acknowledge(status: Self.abort, next: offset), .report(.skipped(file.piece))] + next(now: now)
        }
        current?.bytes += data
        current?.checksum = checksum
        deadline = now + Self.patience
        var steps = [Step.acknowledge(status: 0, next: count)]
        if file != .list { steps.append(.report(.progress(file.piece, bytes: count))) }
        return count == size ? steps + complete(now: now) : steps
    }

    /// The app has the file on disk, or could not keep it.
    package mutating func stored(_ isSafe: Bool, now: Double) -> [Step] {
        guard isStoring, let file = current?.file else { return [] }
        isStoring = false
        return (isSafe && marks(file) ? [.mark(file)] : []) + next(now: now)
    }

    // MARK: Inside

    private func marks(_ file: WatchFile) -> Bool { marksSynced && file.kind.pilesUp && !file.isSynced }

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
            return [.report(.received(partial.file.piece, partial.bytes))]
        }
        let files = WatchFile.files(in: partial.bytes)
        // Faults first: they are small, and when asking for one ends badly it is clear which one it was.
        for file in files.filter(\.kind.isFault) + files.filter({ !$0.kind.isFault }) {
            switch wish(file) {
            case .fetch: waiting.append(file)
            case .have where marks(file) && !hasLookedAgain: old.append(file)
            case .have, .ignore: break
            }
        }
        // The oldest health files first: those stand in the way.
        func rank(_ file: WatchFile) -> (Int, UInt32) { (file.kind == .monitoring ? 0 : 1, file.stamp) }
        old = Array(old.sorted { rank($0) < rank($1) }.prefix(Self.mostOld))
        return [.report(.started(waiting.map(\.piece)))] + next(now: now)
    }

    private mutating func next(now: Double) -> [Step] {
        (current, deadline, isMarking) = (nil, nil, false)
        guard !waiting.isEmpty else {
            if !old.isEmpty {
                (isMarking, deadline) = (true, now + Self.patience)
                return [.mark(old.removeFirst())]
            }
            guard marked > 0, !hasLookedAgain else { return [.report(.finished), .done(isComplete: true)] }
            hasLookedAgain = true
            return [.report(.marked(marked)), begin(Partial(file: .list), now: now)]
        }
        var partial = Partial(file: waiting.removeFirst())
        if let resumable, resumable.file == partial.file {
            (partial.bytes, partial.checksum) = (resumable.bytes, resumable.checksum)
            self.resumable = nil
        }
        return [begin(partial, now: now)]
    }
}
