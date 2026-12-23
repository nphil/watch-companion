import Foundation
import WatchLink

/// The watch's files as they came. Everything else can be computed from them again.
struct FileShelf: Sendable {
    private let folder = URL.applicationSupportDirectory.appending(path: "watch-files", directoryHint: .isDirectory)

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    var all: [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Files the watch made in the last days.
    func recent(days: Int, now: Date = .now) -> [URL] {
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        return all.filter { file in
            let parts = file.lastPathComponent.split(separator: "-")
            return parts.count == 4 && UInt32(parts[2]).map { PhoneTime.date($0) >= from } == true
        }
    }

    /// The file of the current day keeps growing, so the size has to match too.
    func has(_ file: WatchFile) -> Bool {
        let values = try? place(of: file).resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize == file.size
    }

    /// False when it could not be written; the watch then keeps it for the next sync.
    func keep(_ file: WatchFile, _ bytes: [UInt8]) -> Bool {
        (try? Data(bytes).write(to: place(of: file), options: .atomic)) != nil
    }

    private func place(of file: WatchFile) -> URL {
        folder.appending(path: "\(file.kind.type)-\(file.kind.subtype)-\(file.stamp)-\(file.number).fit")
    }
}
