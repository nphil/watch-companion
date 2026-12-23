import Foundation
import WatchLink

/// The watch's data as it came. Everything else can be computed from it again.
struct FileShelf: Sendable {
    private let folder = URL.applicationSupportDirectory.appending(path: "watch-files", directoryHint: .isDirectory)

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    var all: [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Pieces the watch made in the last days.
    func recent(days: Int, now: Date = .now) -> [URL] {
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        return all.filter {
            (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now >= from
        }
    }

    /// The piece of the current day keeps growing, so the size has to match too.
    func has(_ piece: WatchPiece) -> Bool {
        let values = try? place(of: piece).resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize == piece.size
    }

    /// False when it could not be written; the watch then keeps it for the next sync.
    func keep(_ piece: WatchPiece, _ bytes: [UInt8]) -> Bool {
        let file = place(of: piece)
        guard (try? Data(bytes).write(to: file, options: .atomic)) != nil else { return false }
        // Dated as the watch dates it, for `recent`.
        if let date = piece.date {
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path(percentEncoded: false))
        }
        return true
    }

    private func place(of piece: WatchPiece) -> URL { folder.appending(path: piece.name) }
}
