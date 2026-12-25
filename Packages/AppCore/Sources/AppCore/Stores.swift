import Foundation
import Synchronization
import WatchData
import WatchStore

/// The data of the watches: one `WatchStore` each, in its own folder. A folder is opened once and shared, so that
/// the link, the screens and Home Assistant work on the same store.
public final class Stores: Sendable {
    private let folder: URL
    private let opened = Mutex<[String: WatchStore]>([:])

    public init(in folder: URL) {
        self.folder = folder
    }

    /// The store of the watch with this serial number. It reads the disk: not on the main thread. After an update its
    /// files are read again by `WatchStore.readAgain`, which whoever opens it has to call.
    public func store(serial: String, reader: any WatchReader) throws -> WatchStore {
        let name = String(serial.filter { $0.isLetter || $0.isNumber || $0 == "-" })
        return try opened.withLock { opened in
            if let store = opened[name] { return store }
            let place = folder.appending(path: "watch-\(name)", directoryHint: .isDirectory)
            #if os(iOS)
            // Readable in the background after a restart, once the phone was unlocked. Everything inside inherits
            // it, and the folder is part of the backup.
            try FileManager.default.createDirectory(
                at: place, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            #endif
            let store = try WatchStore(folder: place, reader: reader)
            opened[name] = store
            return store
        }
    }
}
