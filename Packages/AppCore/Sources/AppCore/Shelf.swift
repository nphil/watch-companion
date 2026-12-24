import Foundation
import WatchLink

/// Why the watch does not have one.
public enum ShelfFailure: String, Codable, Sendable { case refused, silent }

/// Something kept on the iPhone to go to a watch: a route, a workout.
public protocol Shelved: Codable, Equatable, Identifiable, Sendable where ID == String {
    /// The name of the list's file.
    static var listName: String { get }
    /// The endings of the files each may have beside the list, named after its ID.
    static var fileEndings: [String] { get }

    var name: String { get }
    /// It goes to the watch as soon as one is there.
    var isWanted: Bool { get set }
    /// The watch that has it.
    var sentTo: String? { get set }
    var failure: ShelfFailure? { get set }
}

/// Those of one kind on this iPhone, newest first, kept in a folder of their own.
public actor Shelf<Item: Shelved> {
    public private(set) var items: [Item]
    let folder: URL

    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = try? Data(contentsOf: folder.appending(path: "\(Item.listName).json"))
        items = kept.flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    public func remove(_ id: String) {
        items.removeAll { $0.id == id }
        for ending in Item.fileEndings {
            try? FileManager.default.removeItem(at: folder.appending(path: "\(id).\(ending)"))
        }
        keep()
    }

    public func want(_ id: String, _ isWanted: Bool) {
        change(id) { ($0.isWanted, $0.failure) = (isWanted, nil) }
    }

    /// What the link said about one that was on its way to the watch with serial `serial`. A lost link changes
    /// nothing: it still waits.
    public func heard(_ event: SendEvent, on serial: String) {
        switch event {
        case .sent(let id): change(id) { ($0.isWanted, $0.sentTo, $0.failure) = (false, serial, nil) }
        case .failed(let id, .refused): change(id) { ($0.isWanted, $0.failure) = (false, .refused) }
        case .failed(let id, .silent): change(id) { ($0.isWanted, $0.failure) = (false, .silent) }
        case .failed(_, .interrupted), .sending: break
        }
    }

    func insert(_ item: Item) {
        items.insert(item, at: 0)
        keep()
    }

    func change(_ id: String, _ body: (inout Item) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        body(&items[i])
        keep()
    }

    private func keep() {
        let list = folder.appending(path: "\(Item.listName).json")
        try? JSONEncoder().encode(items).write(to: list, options: .atomic)
    }
}
