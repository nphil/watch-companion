import WatchLink

/// What an app's own file (`.prg`) says about itself: enough to know that it is the app it claims to be.
public struct AppFile: Equatable, Sendable {
    public let id: String
    public let kind: WatchApp.Kind

    /// Nil when the bytes are no app, or not complete.
    ///
    /// The file is a chain of sections, each with a mark and a length, highest byte first, up to an empty mark. The
    /// one that says where the app starts holds its ID and what kind of app it is.
    public init?(_ bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        guard bytes.prefix(3) == [0xD0, 0x00, 0xD0] else { return nil }
        var found: (id: String, kind: WatchApp.Kind)?
        do throws(ByteReader.Truncated) {
            while true {
                let mark = UInt32(bigEndian: try reader.read()), size = UInt32(bigEndian: try reader.read())
                let content = try reader.take(Int(size))
                if mark == 0 { break }
                if mark == 0x6060_C0DE, content.count >= 38 {
                    let entry = content.dropFirst(2)  // after the number of entries
                    let kinds: [UInt8: WatchApp.Kind] = [0: .face, 1: .app, 2: .field, 3: .widget, 5: .audio]
                    found = (entry.prefix(16).map { String(format: "%02x", $0) }.joined(),
                             kinds[entry[entry.startIndex + 35]] ?? .other)
                }
            }
        } catch {
            return nil
        }
        guard let found else { return nil }
        (id, kind) = found
    }
}
