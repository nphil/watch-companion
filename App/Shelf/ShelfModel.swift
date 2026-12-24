import AppCore
import Diagnostics
import Foundation
import Observation
import WatchLink

/// The radio's side of routes and workouts: the link, or a made-up watch.
protocol SendingLink: AnyObject, Sendable {
    /// False when no watch is there.
    func sendFile(_ file: OutgoingFile) async -> Bool
    func cancelFile(id: String) async
}

/// A file made for the watch, and what is in it for the journal: "120 points".
struct MadeFile: Sendable {
    var bytes: [UInt8]
    var holds: String
}

extension ShelfFailure {
    /// What the pages say.
    var words: String {
        switch self {
        case .refused: "Not accepted"
        case .silent: "No answer"
        }
    }
}

/// Routes or workouts as the screens show them: what is kept on this iPhone and what is on its way to the watch.
@MainActor
@Observable
final class ShelfModel<Item: Shelved> {
    /// Where the screens should go: a file was opened, or something new was made.
    enum Request: Equatable {
        case list, item(String)
    }

    /// One under way. A later start of the same one has another `token`.
    private struct Sending {
        let token = UUID()
        var holds = "", bytes = 0
        var began: ContinuousClock.Instant?
    }

    /// Nil until read.
    var items: [Item]?
    /// The share that arrived, of each on its way.
    private(set) var progress: [String: Double] = [:]
    /// The serial of the watch met last.
    private(set) var serial: String?
    var request: Request?
    /// A short answer for the pages to show.
    var answer: String?

    @ObservationIgnored let shelf: Shelf<Item>
    @ObservationIgnored private var sending: [String: Sending] = [:]
    /// Those whose end is told in words, as no button shows it: the name of the list they go to.
    @ObservationIgnored private var told: [String: String] = [:]
    /// The last change on its way to the shelf: one after the other, and reading comes after it.
    @ObservationIgnored private var keeping: Task<Void, Never>?
    @ObservationIgnored private let link: any SendingLink
    @ObservationIgnored private let kind: OutgoingFile.Kind
    /// Nil for a brand whose watches take none, and for one that is gone or has nothing to send.
    @ObservationIgnored private let make: (@Sendable (String) async -> MadeFile?)?
    /// Never a name or a place.
    @ObservationIgnored private let note: (String, LogLevel) -> Void

    init(_ kind: OutgoingFile.Kind, shelf: Shelf<Item>, link: any SendingLink,
         make: (@Sendable (String) async -> MadeFile?)?, note: @escaping (String, LogLevel) -> Void) {
        (self.kind, self.shelf, self.link, self.make, self.note) = (kind, shelf, link, make, note)
        Task { await reload() }
    }

    func reload() async {
        var last: Task<Void, Never>?
        var read: [Item]
        repeat {
            last = keeping
            await last?.value
            read = await shelf.items
        } while keeping != last
        items = read
    }

    func meet(serial: String?) { self.serial = serial }

    func item(_ id: String) -> Item? { items?.first { $0.id == id } }

    func isOnWatch(_ item: Item) -> Bool { item.sentTo != nil && item.sentTo == serial }

    // MARK: Coming in

    /// Goes to the one just added.
    func show(added id: String?) async {
        guard let id else { return answer = "Not saved" }
        await reload()
        request = .item(id)
    }

    /// A file that cannot be read.
    func refuse(_ words: String) {
        request = .list
        answer = words
    }

    // MARK: Changing

    /// `write` puts a change on the shelf. What was on its way is the old one: it starts again.
    func change(_ id: String, _ write: @escaping @Sendable (Shelf<Item>) async -> Void) {
        let before = keeping
        keeping = Task {
            await before?.value
            if sending[id] != nil {
                forget(id)
                await link.cancelFile(id: id)
            }
            await write(shelf)
        }
        Task {
            await reload()
            if item(id)?.isWanted == true { await push(id) }
        }
    }

    func delete(_ id: String) {
        items?.removeAll { $0.id == id }
        told[id] = nil
        forget(id)
        Task {
            await link.cancelFile(id: id)
            await keeping?.value
            await shelf.remove(id)
            await reload()
        }
    }

    // MARK: To the watch

    /// Now, or as soon as the watch is back. With the name of a list the end of it is told in words.
    func send(_ id: String, to list: String? = nil) {
        told[id] = list
        Task {
            await keeping?.value
            await shelf.want(id, true)
            await reload()
            await push(id)
        }
    }

    func stop(_ id: String) {
        forget(id)
        told[id] = nil
        Task {
            await shelf.want(id, false)
            await link.cancelFile(id: id)
            await reload()
        }
    }

    func watchIsReady() {
        Task {
            await reload()
            for item in items ?? [] where item.isWanted { await push(item.id) }
        }
    }

    /// Hears of every file that goes, its own and others.
    func heard(_ event: SendEvent) {
        let id = switch event {
        case .sending(let id, _), .sent(let id), .failed(let id, _): id
        }
        guard sending[id] != nil || item(id) != nil else { return }
        switch event {
        case .sending(_, let share):
            if sending[id]?.began == nil { sending[id]?.began = .now }
            progress[id] = share
            return
        case .sent:
            if let done = sending[id] { note(words(done), .normal) }
            if let list = told.removeValue(forKey: id) { answer = "Added to \(list)" }
        case .failed(_, let failure):
            note(words(failure), .problem)
            if let end = Self.end(failure), told.removeValue(forKey: id) != nil { answer = end.words }
        }
        sending[id] = nil
        Task {
            await shelf.heard(event, on: serial ?? "")
            await reload()
            // Only now, so that the button does not fall back for a moment.
            if sending[id] == nil { progress[id] = nil }
        }
    }

    private func forget(_ id: String) {
        sending[id] = nil
        progress[id] = nil
    }

    private func push(_ id: String) async {
        guard let make, sending[id] == nil else { return }
        var under = Sending()
        sending[id] = under
        let made = await make(id)
        // Stopped, changed or deleted while the file was made.
        guard sending[id]?.token == under.token else { return }
        guard let made else { return forget(id) }
        (under.holds, under.bytes) = (made.holds, made.bytes.count)
        sending[id] = under
        if !(await link.sendFile(OutgoingFile(kind, id: id, bytes: made.bytes))) { forget(id) }
    }

    /// Nil for one that was cut off: it goes again.
    private static func end(_ failure: SendFailure) -> ShelfFailure? {
        switch failure {
        case .refused: .refused
        case .silent: .silent
        case .interrupted: nil
        }
    }

    // MARK: The journal

    private var noun: String {
        switch kind {
        case .route: "Route"
        case .workout: "Workout"
        }
    }

    private func words(_ sent: Sending) -> String {
        let took = sent.began.map { ContinuousClock.now - $0 } ?? .zero
        let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
        let size = max(1, (sent.bytes + 500) / 1000)
        return "\(noun): \(sent.holds), \(size) KB, sent in \(String(format: "%.1f", seconds)) s"
    }

    private func words(_ failure: SendFailure) -> String {
        func place(_ step: SendFailure.Step) -> String {
            switch step {
            case .place: "when asked for a place"
            case .start: "at the start"
            case .piece: "at a piece"
            }
        }
        return switch failure {
        case .refused(let step, let code, let isOutright):
            "\(noun): refused \(place(step)) (\(isOutright ? "answer " : "")\(code))"
        case .silent(let step): "\(noun): no answer \(place(step))"
        case .interrupted: "\(noun): cut off"
        }
    }
}
