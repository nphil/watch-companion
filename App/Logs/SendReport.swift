import Diagnostics
import Foundation
import UIKit

/// The report, only ever on a tap: the whole journal, the settings answers and the watch's files as attachments under
/// one title. The watch's files go zipped, a zip for every 12 MB of them: a server takes 15 MB a file.
struct ReportContents: Sendable {
    var documents: [URL]
    var watchFiles: [URL]
}

extension Logs {
    /// Starts once `isReady` says so: settings that are just being read belong into it.
    func sendReport(when isReady: @escaping @MainActor () -> Bool, _ contents: @escaping @MainActor () -> ReportContents) async {
        switch report {
        case .waiting, .packing, .sending: return
        default: break
        }
        guard !isSample, config != nil else { return }
        report = isReady() ? .packing : .waiting
        await withBackgroundTime("Report") { [weak self] in
            while await !isReady(), !Task.isCancelled { try? await Task.sleep(for: .seconds(0.3)) }
            await self?.upload(contents())
        }
    }

    private func upload(_ contents: ReportContents) async {
        report = .packing
        let folder = URL.temporaryDirectory.appending(path: "report", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard let config, let files = try? await Self.pack(contents.documents, contents.watchFiles, into: folder) else {
            report = .failed(.ready)
            return
        }
        for (index, file) in files.enumerated() {
            report = .sending(index + 1, of: files.count)
            let request = config.put(title: Self.title, text: "launch=\(launch) report \(index + 1)/\(files.count)",
                                     file: file.lastPathComponent, priority: 2)
            let outcome = await NtfyClient.send(request, file: file)
            guard outcome.answer == .accepted else {
                report = .failed(Self.state(outcome.answer))
                return
            }
        }
        report = .sent
    }

    /// Copies, so that the journal does not grow while it goes, and zips the watch's files.
    @concurrent
    private static func pack(_ documents: [URL], _ watchFiles: [URL], into folder: URL) async throws -> [URL] {
        let files = FileManager.default
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var packed: [URL] = []
        for document in documents {
            let copy = folder.appending(path: document.lastPathComponent)
            try files.copyItem(at: document, to: copy)
            packed.append(copy)
        }
        let sizes = watchFiles.map { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        let groups = FileGroups.of(sizes, limit: 12_000_000)
        for (number, group) in groups.enumerated() {
            let name = groups.count > 1 ? "watch-files-\(number + 1)" : "watch-files"
            let part = folder.appending(path: name, directoryHint: .isDirectory)
            try files.createDirectory(at: part, withIntermediateDirectories: true)
            for index in group {
                let file = watchFiles[index]
                var copy = part.appending(path: file.lastPathComponent)
                if files.fileExists(atPath: copy.path) { copy = part.appending(path: "\(index)-\(file.lastPathComponent)") }
                try files.copyItem(at: file, to: copy)
            }
            packed.append(try zip(part))
        }
        return packed
    }

    /// iOS zips a folder that is read for uploading.
    private nonisolated static func zip(_ folder: URL) throws -> URL {
        let target = folder.appendingPathExtension("zip")
        var refusal: NSError?
        var copy: Result<Void, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &refusal) { zip in
            copy = Result { try FileManager.default.copyItem(at: zip, to: target) }
        }
        if let refusal { throw refusal }
        try copy?.get()
        return target
    }
}
