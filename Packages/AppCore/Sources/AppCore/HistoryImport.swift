import Foundation
import WatchData
import WatchStore
import Zip

/// Brings a person's past from a maker's export into the watch's store, where it lands like what the watch itself
/// sent, and hands all the recordings kept there out again.
public enum HistoryImport {
    /// How far an import is, and what it has brought so far.
    public struct Progress: Equatable, Sendable {
        /// Of the work, 0 to 1: the export by the size of its parts, then the names.
        public var share = 0.0
        /// What the store holds now that it did not before.
        public var activities = 0
        public var nights = 0
        public var days = 0
        /// Recordings found, and those that brought something.
        public var found = 0
        public var added = 0
        /// Recordings that say nothing the app keeps, or are too large to be one.
        public var skipped = 0
        /// Parts of the export that cannot be read.
        public var damaged = 0

        public var isNothingNew: Bool { added == 0 && activities == 0 && nights == 0 && days == 0 }
    }

    /// This many recordings, or this many bytes of them, are stored at a time: what is held in memory.
    static let batchCount = 50
    static let batchBytes = 8 << 20
    /// The end of the progress is for the names, which are given when everything is in.
    private static let namesShare = 0.02

    /// Reads what is at `url` into `store`. Cancelling the task stops it between two recordings and leaves the store
    /// whole; the same export given again goes quickly over what is there. `scratch` is a folder of the import's own,
    /// removed when it ends. `defaultUTCOffset` (seconds) is for recordings that carry no time zone.
    @concurrent
    public static func run(_ url: URL, reader: any HistoryReader, store: WatchStore, defaultUTCOffset: Int,
                           scratch: URL, progress: @Sendable (Progress) -> Void = { _ in }) async throws -> Progress {
        try? FileManager.default.removeItem(at: scratch)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let before = try store.holdings()
        var report = Progress()
        var batch: [[UInt8]] = []
        var bytes = 0
        var names: [Int: String] = [:]

        func keep() throws {
            guard !batch.isEmpty else { return }
            let wanted = held(batch, by: reader)
            report.skipped += batch.count - wanted.count
            batch.removeAll(keepingCapacity: true)
            bytes = 0
            report.added += try store.importFiles(wanted, defaultUTCOffset: defaultUTCOffset)
                .count { $0 != .unchanged }
            let now = try store.holdings()
            report.activities = now.activities - before.activities
            report.nights = now.nights - before.nights
            report.days = now.days - before.days
            progress(report)
        }

        try reader.walk(url, scratch: scratch) { find, share in
            report.share = share * (1 - namesShare)
            switch find {
            case .recording(let recording):
                report.found += 1
                batch.append(recording)
                bytes += recording.count
                if batch.count >= batchCount || bytes >= batchBytes { try keep() }
            case .name(let name, let start): names[start] = name
            case .tooLarge: report.skipped += 1
            case .damaged: report.damaged += 1
            }
        }
        try keep()
        try give(names, to: store) { share in
            report.share = 1 - namesShare * (1 - share)
            progress(report)
        }
        report.share = 1
        progress(report)
        return report
    }

    /// The recordings that say something, told apart on all cores: that takes longest after storing.
    private static func held(_ batch: [[UInt8]], by reader: any HistoryReader) -> [[UInt8]] {
        var keeps = [Bool](repeating: false, count: batch.count)
        keeps.withUnsafeMutableBufferPointer { buffer in
            // Every turn writes a place of its own.
            nonisolated(unsafe) let places = buffer
            DispatchQueue.concurrentPerform(iterations: batch.count) { places[$0] = reader.holds(batch[$0]) }
        }
        return zip(batch, keeps).compactMap { $1 ? $0 : nil }
    }

    /// Gives activities the names they had. An activity begins within two seconds of when the export says; a name
    /// typed here stays.
    private static func give(_ names: [Int: String], to store: WatchStore, progress: (Double) -> Void) throws {
        for (number, (start, name)) in names.enumerated() {
            try Task.checkCancellation()
            if number % 25 == 0 { progress(Double(number) / Double(names.count)) }
            for off in [0, -1, 1, -2, 2] {
                let id = "act-\(start + off)"
                guard let activity = try store.activity(id: id) else { continue }
                if activity.name != name, try store.hasOwnName(activity: id) {
                    try store.rename(activity: id, to: name)
                }
                break
            }
        }
    }

    /// Writes every recording the store keeps into one ZIP at `url`, which an import takes again. `suffix` is what
    /// the recordings are called, without the dot. Nothing is left at `url` when it fails.
    @concurrent
    public static func export(_ store: WatchStore, suffix: String, to url: URL,
                              progress: @Sendable (Double) -> Void = { _ in }) async throws {
        let files = try store.fileURLs()
        do {
            var writer = try ZipWriter(url)
            for (number, file) in files.enumerated() {
                try Task.checkCancellation()
                let name = file.deletingPathExtension().lastPathComponent
                try writer.add("\(name).\(suffix)", Data(contentsOf: file))
                if number % 25 == 0 { progress(Double(number) / Double(files.count)) }
            }
            try writer.finish()
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
