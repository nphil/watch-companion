import Foundation
import WatchLink

/// What the watch wrote down about things that went wrong on it: an app that ended with an error, a forced restart.
/// Kept as it came and apart from the data, only to find the cause.
public struct WatchFaults: Sendable {
    /// After so many tries without a result a report is left alone: asking for it may be what goes wrong.
    private static let tries = 2
    private static let largest = 500_000

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder.appending(path: "faults", directoryHint: .isDirectory)
    }

    /// Whether to fetch it. A yes counts as a try.
    public func wish(for piece: WatchPiece) -> PieceWish {
        guard piece.size <= Self.largest, !has(piece) else { return .ignore }
        var tried = tried
        guard tried[Self.key(piece), default: 0] < Self.tries else { return .ignore }
        tried[Self.key(piece), default: 0] += 1
        // Without the note a report that breaks the link would be asked for again and again.
        return (try? write(tried)) == nil ? .ignore : .fetch
    }

    public func keep(_ piece: WatchPiece, _ bytes: [UInt8]) -> Bool {
        var tried = tried
        tried[Self.key(piece)] = nil
        return (try? Data(bytes).write(to: place(piece), options: .atomic)) != nil && (try? write(tried)) != nil
    }

    /// Oldest first.
    public var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// What a person can read of a report: its lines when it is text, else the words in it, else how it begins.
    public static func words(_ bytes: [UInt8]) -> [String] {
        if let text = String(validating: bytes, as: UTF8.self), !text.contains("\0") {
            let lines = text.split(whereSeparator: \.isNewline).map { String($0.prefix(200)) }
            return lines.count <= 120 ? lines : lines.prefix(40) + ["…"] + lines.suffix(79)
        }
        let words = bytes.split { !(0x20...0x7E).contains($0) }.filter { $0.count >= 5 }
        guard words.isEmpty else { return words.prefix(40).map { String(decoding: $0.prefix(200), as: UTF8.self) } }
        return bytes.isEmpty ? [] : [bytes.prefix(64).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()]
    }

    // MARK: Inside

    /// A longer copy of the same report is another one.
    private static func key(_ piece: WatchPiece) -> String { "\(piece.name) \(piece.size)" }
    private func place(_ piece: WatchPiece) -> URL { folder.appending(path: piece.name) }
    private var notes: URL { folder.appending(path: "tried.json") }

    private func has(_ piece: WatchPiece) -> Bool {
        (try? place(piece).resourceValues(forKeys: [.fileSizeKey]))?.fileSize == piece.size
    }

    private var tried: [String: Int] {
        (try? Data(contentsOf: notes)).flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
    }

    private func write(_ tried: [String: Int]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(tried).write(to: notes, options: .atomic)
    }
}
