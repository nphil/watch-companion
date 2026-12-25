import Foundation
import GarminFiles
import WatchData
import Zip

/// The export of the maker's account page ("Export Your Data"): a ZIP with the person's recordings in ZIPs inside it,
/// and JSON files about them. Names and folders differ between accounts and years, so everything is told apart by what
/// is in it. Also takes a single recording or a ZIP of them, from anywhere.
public struct GarminHistory: HistoryReader {
    /// No recording is this large; whatever claims to be is skipped.
    static let recordingLimit = 64 << 20
    /// An export holds ZIPs inside its ZIP; anything deeper is not an export.
    private static let depth = 3
    private let reserve: Int

    /// An archive packed inside the export is unpacked to a file only while `reserve` bytes stay free beside it, so
    /// that nothing else on the phone runs out of room.
    public init(reserve: Int = 2 << 30) {
        self.reserve = reserve
    }

    public func walk(_ url: URL, scratch: URL, _ found: (HistoryFind, Double) throws -> Void) throws {
        let file = try FileSlice(contentsOf: url)
        if Self.isFit(try file.bytes(at: 0, count: min(12, file.count))) {
            let bytes = file.count <= Self.recordingLimit ? HistoryFind.recording(try file.bytes(at: 0, count: file.count))
                : .tooLarge
            try found(bytes, 1)
            return
        }
        try walk(ZipReader(file), depth: 0, from: 0, to: 1, scratch: scratch, found)
    }

    public func holds(_ recording: [UInt8]) -> Bool {
        guard let file = try? GarminFile(recording) else { return false }
        // Only the kinds that say something about the wearer: a course has points and laps too, and would be an
        // activity.
        switch file.kind {
        case .activity, .monitoring, .sleep, .heartRateVariability, .metrics, .solar: break
        case .changelog, .other: return false
        }
        let report = file.report
        return report.monitoring != nil || report.sleep != nil || report.heartRateVariability != nil
            || report.metrics != nil || report.activity != nil || !report.solar.isEmpty || !report.battery.isEmpty
    }

    /// Bytes free for what a person asked to have written; all there could be where the system does not say.
    private static func room(at folder: URL) -> Int {
        #if canImport(Darwin)
        var folder = folder
        folder.removeAllCachedResourceValues()
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        let free = (try? folder.resourceValues(forKeys: [key]))?.volumeAvailableCapacityForImportantUsage
        return free.map { Int($0) } ?? .max
        #else
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: folder.path(percentEncoded: false))
        return (attributes?[.systemFreeSize] as? NSNumber)?.intValue ?? .max
        #endif
    }

    private static func isFit(_ bytes: [UInt8]) -> Bool {
        bytes.count >= 12 && bytes[8..<12].elementsEqual(".FIT".utf8)
    }

    private static func isZip(_ bytes: [UInt8]) -> Bool {
        bytes.count >= 4 && bytes[0..<4].elementsEqual([0x50, 0x4B, 0x03, 0x04])
    }

    private func walk(_ zip: ZipReader, depth: Int, from: Double, to: Double, scratch: URL,
                      _ found: (HistoryFind, Double) throws -> Void) throws {
        // Newest first, so that the last months show up at once.
        let entries = zip.entries.filter { !$0.isFolder && $0.size > 0 }
            .sorted { ($0.modified, $0.packed) > ($1.modified, $1.packed) }
        let whole = entries.reduce(0) { $0 + Double($1.packed) }
        var done = 0.0
        for entry in entries {
            try Task.checkCancellation()
            let start = from + (to - from) * done / max(whole, 1)
            done += Double(entry.packed)
            let end = from + (to - from) * done / max(whole, 1)
            switch try content(of: entry, in: zip, depth: depth, scratch: scratch) {
            case .none: break
            case .find(let find): try found(find, end)
            case .names(let names):
                for name in names { try found(.name(name.name, start: name.start), end) }
            case .archive(let inner, let temporary):
                defer { temporary.map { try? FileManager.default.removeItem(at: $0) } }
                try walk(inner, depth: depth + 1, from: start, to: end, scratch: scratch, found)
            }
        }
        if zip.isCut { try found(.damaged, to) }
    }

    private enum Content {
        case none
        case find(HistoryFind)
        case names([ExportName])
        /// With the file it was unpacked to.
        case archive(ZipReader, temporary: URL?)
    }

    /// What one file of the archive is. What cannot be read of it is damaged; a full disk is not.
    private func content(of entry: ZipEntry, in zip: ZipReader, depth: Int, scratch: URL) throws -> Content {
        let lower = entry.name.lowercased()
        do {
            let start = try zip.start(of: entry, count: 4096)
            if Self.isZip(start) {
                guard depth + 1 < Self.depth else { return .none }
                if let slice = try zip.stored(entry) { return .archive(try ZipReader(slice), temporary: nil) }
                // Writing stops at the size the archive names, so this is all it can take.
                guard entry.size <= Self.room(at: scratch) - reserve else { throw CocoaError(.fileWriteOutOfSpace) }
                let temporary = scratch.appending(path: "inner-\(depth)-\(UUID().uuidString)")
                do {
                    try zip.write(entry, to: temporary, limit: entry.size)
                    return .archive(try ZipReader(contentsOf: temporary), temporary: temporary)
                } catch {
                    try? FileManager.default.removeItem(at: temporary)
                    throw error
                }
            }
            if Self.isFit(start) {
                guard entry.size <= Self.recordingLimit else { return .find(.tooLarge) }
                return .find(.recording(try zip.data(of: entry, limit: Self.recordingLimit)))
            }
            if ExportName.areIn(start) {
                guard entry.size <= Self.recordingLimit else { return .none }
                return .names(ExportName.read(try zip.data(of: entry, limit: Self.recordingLimit)))
            }
            // Whatever says it is a recording or an archive and does not start like one was broken on the way.
            return lower.hasSuffix(".fit") || lower.hasSuffix(".zip") ? .find(.damaged) : .none
        } catch is ZipError {
            return .find(.damaged)
        }
    }
}
