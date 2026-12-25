import AppCore
import Foundation
import Observation
import WatchData
import WatchStore
import Zip

/// What the page History shows and does: bringing a person's past in from the maker's export, and sharing every
/// recording out again.
@MainActor
@Observable
final class HistoryModel {
    static let shared = HistoryModel()

    /// How much the iPhone holds.
    struct Summary: Equatable {
        /// The first local day with anything, in days since 1970.
        var first: Int?
        var activities = 0
        var nights = 0
        var days = 0
    }

    /// A ZIP of all recordings, ready to be shared.
    struct Archive: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private(set) var summary = Summary()
    /// How far the import is, while one runs.
    private(set) var importing: Double?
    /// What was wrong with the last one.
    private(set) var failure: String?
    /// The short answer for the page.
    var answer: String?
    /// A file was opened from elsewhere: the page should come up.
    var isAsked = false
    /// How far the export is, while one runs.
    private(set) var exporting: Double?
    var archive: Archive?

    @ObservationIgnored private var job: Task<Void, Never>?
    /// What `job` reads.
    @ObservationIgnored private var reading: URL?

    private static let scratch = URL.temporaryDirectory.appending(path: "history-import", directoryHint: .isDirectory)

    private init() {}

    /// "since Mar 2021" once there is something older than a month, else nothing.
    func since(_ book: Book) -> String {
        guard let first = shown(book).first, first < book.today - 31 else { return "" }
        let style = Date.FormatStyle(locale: book.words.locale, timeZone: .gmt).month(.abbreviated).year()
        return "since \(Date(timeIntervalSince1970: Double(first) * 86400).formatted(style))"
    }

    /// The made-up watch has a made-up past.
    func shown(_ book: Book) -> Summary {
        book.isSample ? Summary(first: book.today - 1700, activities: 412, nights: 1130, days: 1655) : summary
    }

    func refresh() async {
        guard let store = await Self.store(), let held = try? await Self.holdings(store) else {
            summary = Summary()
            return
        }
        summary = Summary(first: held.first?.daysSince1970, activities: held.activities, nights: held.nights,
                          days: held.days)
    }

    // MARK: Import

    /// A file opened from elsewhere: import it, and show the page.
    func open(_ url: URL) {
        isAsked = true
        add(url)
    }

    func add(_ url: URL) {
        guard job == nil, let support = LinkModel.shared.kind.history else {
            if url != reading { Self.discard(url) }
            return
        }
        (importing, failure, answer, reading) = (0, nil, nil, url)
        let job = Task {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer {
                Self.discard(url)
                if isScoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                guard let store = await Self.store() else { throw CocoaError(.fileWriteUnknown) }
                await Self.fetch(url)
                let report = try await HistoryImport.run(
                    url, reader: support.reader, store: store, defaultUTCOffset: TimeZone.current.secondsFromGMT(),
                    scratch: Self.scratch
                ) { progress in
                    Task { @MainActor in HistoryModel.shared.take(progress) }
                }
                answer = words(report)
            } catch is CancellationError {
                answer = "Stopped"
            } catch {
                LinkModel.shared.journal.note("History: \(error)", .problem, live: "History import failed")
                failure = Self.words(error)
            }
            importing = nil
            await refresh()
        }
        self.job = job
        Task {
            await LongJob.follow(job, title: "Importing history")
            (self.job, reading) = (nil, nil)
        }
    }

    /// A file another app handed over is a copy of ours: it goes once it has served, or cannot.
    private static func discard(_ url: URL) {
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
    }

    /// Removes what an import that was killed left, gigabytes at times: the archives handed over and the parts
    /// unpacked from them. For the launch, while nothing runs.
    func clearLeftovers() {
        guard job == nil else { return }
        let files = FileManager.default
        try? files.removeItem(at: Self.scratch)
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        // The file the app is being launched with lies there too, and has only just arrived.
        let before = Date.now - 60
        let key = URLResourceKey.addedToDirectoryDateKey
        for url in (try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [key])) ?? []
        where url.pathExtension.lowercased() == "zip" {
            if let added = (try? url.resourceValues(forKeys: [key]))?.addedToDirectoryDate, added < before {
                try? files.removeItem(at: url)
            }
        }
    }

    func stop() {
        job?.cancel()
    }

    private func take(_ progress: HistoryImport.Progress) {
        // A late report of an import that has ended.
        guard importing != nil else { return }
        importing = progress.share
        LongJob.show(progress.share)
    }

    /// A file in iCloud Drive may still be there only; reading through the coordinator brings it.
    @concurrent
    private static func fetch(_ url: URL) async {
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { _ in }
    }

    private func words(_ report: HistoryImport.Progress) -> String {
        if report.found == 0 { return report.damaged > 0 ? "Damaged file" : "No recordings in this file" }
        if report.isNothingNew { return "Nothing new" }
        var parts: [String] = []
        let counts = [(report.activities, "activity", "activities"), (report.nights, "night", "nights")]
        for (count, one, many) in counts where count > 0 { parts.append(said(count, one, many)) }
        if parts.isEmpty, report.days > 0 { parts.append(said(report.days, "day", "days")) }
        if report.damaged > 0 { parts.append(said(report.damaged, "damaged", "damaged")) }
        return parts.isEmpty ? "Up to date" : parts.joined(separator: ", ")
    }

    private func said(_ count: Int, _ one: String, _ many: String) -> String {
        "\(Book.shared.words.number(Double(count))) \(count == 1 ? one : many)"
    }

    private static func words(_ error: any Error) -> String {
        if error is ZipError { return "Not a whole ZIP" }
        if (error as NSError).code == NSFileWriteOutOfSpaceError { return "iPhone is full" }
        return "Could not read it"
    }

    // MARK: Export

    func export() {
        guard exporting == nil, let support = LinkModel.shared.kind.history else { return }
        exporting = 0
        Task {
            let folder = URL.temporaryDirectory.appending(path: "history-export", directoryHint: .isDirectory)
            let url = folder.appending(path: "History.zip")
            do {
                guard let store = await Self.store() else { throw CocoaError(.fileWriteUnknown) }
                try? FileManager.default.removeItem(at: folder)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await HistoryImport.export(store, suffix: support.suffix, to: url) { share in
                    Task { @MainActor in HistoryModel.shared.exporting(share) }
                }
                archive = Archive(url: url)
            } catch {
                LinkModel.shared.journal.note("History export: \(error)", .problem, live: "History export failed")
                answer = (error as NSError).code == NSFileWriteOutOfSpaceError ? "iPhone is full" : "Export failed"
            }
            exporting = nil
        }
    }

    /// The share sheet is done with the file.
    func drop(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func exporting(_ share: Double) {
        if exporting != nil { exporting = share }
    }

    /// The watch's store, once it is open.
    private static func store() async -> WatchStore? {
        _ = await LinkModel.shared.homeSource()
        return await LinkModel.shared.read { $0 }
    }

    @concurrent
    private static func holdings(_ store: WatchStore) async throws -> Holdings {
        try store.holdings()
    }
}
