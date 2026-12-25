import GarminLink

/// The pretend watch's screen for notices: it asks for the texts of each headline, and then for the name of where it comes
/// from. Which texts the real watch asks for is not known yet.
package struct PretendNotices: Sendable {
    package struct Shown: Equatable, Sendable {
        package var category: UInt8
        /// By their number: 1 title, 2 subtitle, 3 text, 4 size, 5 time, 127 actions.
        package var texts: [UInt8: [UInt8]] = [:]
        package var sourceName: String?
    }

    /// Its wearer's own switch.
    package var isOn = true
    /// It finds the first so many pieces damaged.
    package var damages = 0
    /// The most bytes of a text it asks for.
    package var limit: UInt16 = 512
    package private(set) var shown: [UInt32: Shown] = [:]
    package private(set) var pieces = 0

    private var asked: UInt32?
    private var text: [UInt8] = []

    package init() {}

    mutating func receive(headline: [UInt8]) -> [UInt8]? {
        var reader = ByteReader(headline)
        guard let change = try? reader.read(UInt8.self), (try? reader.read(UInt8.self)) != nil,
              let category = try? reader.read(UInt8.self), (try? reader.read(UInt8.self)) != nil,
              let id = try? reader.read(UInt32.self) else { return nil }
        guard change < 2 else {
            shown[id] = nil
            return nil
        }
        shown[id] = Shown(category: category)
        return askTexts(of: id)
    }

    private mutating func askTexts(of id: UInt32) -> [UInt8] {
        (asked, text) = (id, [])
        var out: [UInt8] = [0]
        out.append(little: id)
        out.append(0)
        for number: UInt8 in [1, 2] {
            out.append(number)
            out.append(little: UInt16(64))
        }
        out += [4, 3]
        out.append(little: limit)
        out += [5, 127, 0, 1, 0]
        return out
    }

    /// Checks a piece and says what it thinks of it; the last one brings its next question.
    mutating func receive(piece: [UInt8]) -> (verdict: UInt8, question: [UInt8]?) {
        pieces += 1
        var reader = ByteReader(piece)
        guard let size = try? reader.read(UInt16.self), let checksum = try? reader.read(UInt16.self),
              let start = try? reader.read(UInt16.self) else { return (2, nil) }
        guard Int(start) == text.count else { return (4, nil) }
        let bytes = text + reader.rest()
        guard damages == 0, Checksum.of(bytes) == checksum else {
            damages -= 1
            // It asks again from the start.
            return (3, asked.map { askTexts(of: $0) })
        }
        text = bytes
        guard bytes.count >= Int(size) else { return (0, nil) }
        defer { text = [] }
        return (0, read(bytes))
    }

    private mutating func read(_ bytes: [UInt8]) -> [UInt8]? {
        var reader = ByteReader(bytes)
        guard let id = asked, let kind = try? reader.read(UInt8.self) else { return nil }
        guard kind == 0 else {
            asked = nil
            guard let end = bytes.firstIndex(of: 0), let name = Self.texts(bytes[(end + 1)...])[0] else { return nil }
            shown[id]?.sourceName = String(decoding: name, as: UTF8.self)
            return nil
        }
        guard (try? reader.read(UInt32.self)) == id else { return nil }
        let texts = Self.texts(reader.rest())
        shown[id]?.texts = texts
        return [1] + (texts[0] ?? []) + [0, 0]
    }

    private static func texts(_ bytes: ArraySlice<UInt8>) -> [UInt8: [UInt8]] {
        var reader = ByteReader(bytes), out: [UInt8: [UInt8]] = [:]
        while let number = try? reader.read(UInt8.self), let size = try? reader.read(UInt16.self),
              let text = try? reader.take(Int(size)) { out[number] = Array(text) }
        return out
    }
}
