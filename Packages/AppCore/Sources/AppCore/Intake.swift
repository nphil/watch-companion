import Foundation
import HomeLink
import WatchLink
import WatchStore

extension WatchStore {
    /// What to tell the watch's conversation about a piece it offers.
    public func wish(for piece: WatchPiece) -> PieceWish {
        (try? hasFile(source: piece.name, size: piece.size)) == true ? .have : .fetch
    }

    /// True once the piece is safely stored: only then may the watch be told so.
    public func keep(_ piece: WatchPiece, _ bytes: [UInt8]) -> Bool {
        let offset = TimeZone.current.secondsFromGMT(for: piece.date ?? .now)
        return (try? importFile(bytes, source: piece.name, defaultUTCOffset: offset)) != nil
    }
}

/// What was last learned over the link. Kept with the data, because the app may be started just to send it.
public struct KnownWatch: Codable, Equatable, Sendable {
    public var device: Device
    /// When the watch was last read completely.
    public var synced: Date?
}

/// Call the `remember` methods from one thread at a time.
extension WatchStore {
    private static let knownWatchKey = "app.watch"

    /// Nil until the watch has introduced itself once.
    public var knownWatch: KnownWatch? {
        (try? value(for: Self.knownWatchKey)).flatMap { try? JSONDecoder().decode(KnownWatch.self, from: Data($0.utf8)) }
    }

    public func remember(_ identity: WatchIdentity) throws {
        var device = Device(serial: identity.serial, name: identity.name, maker: identity.maker, model: identity.model,
                            productID: identity.productNumber, firmware: identity.firmware)
        let known = knownWatch
        device.battery = known?.device.battery
        try save(KnownWatch(device: device, synced: known?.synced))
    }

    public func remember(battery: Int, at time: Date = .now) throws {
        guard var known = knownWatch else { return }
        known.device.battery = Device.Battery(t: Int(time.timeIntervalSince1970), percent: battery)
        try save(known)
    }

    public func remember(synced: Date) throws {
        guard var known = knownWatch else { return }
        known.synced = synced
        try save(known)
    }

    private func save(_ watch: KnownWatch) throws {
        try set(String(decoding: try JSONEncoder().encode(watch), as: UTF8.self), for: Self.knownWatchKey)
    }
}
