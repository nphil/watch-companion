/// A value the way the apps on the watch exchange it.
///
/// Two sections, each with a mark and a length, big-endian: every text once, then the values, which point at their
/// texts. The members of a list or dictionary do not follow it directly but after everything of its own level.
package enum WatchObject: Equatable, Sendable {
    package struct Entry: Equatable, Sendable {
        package var key: WatchObject
        package var value: WatchObject

        package init(_ key: WatchObject, _ value: WatchObject) {
            (self.key, self.value) = (key, value)
        }
    }

    case null
    case bool(Bool)
    case number(Int32)
    case long(Int64)
    case float(Float)
    case double(Double)
    case text(String)
    case list([WatchObject])
    case dictionary([Entry])

    /// The longest text it can hold, in UTF-8 bytes: two bytes give the length, a closing zero included.
    package static let longestText = Int(UInt16.max) - 1

    private static let textMark: UInt32 = 0xABCD_ABCD
    private static let valueMark: UInt32 = 0xDA7A_DA7A

    fileprivate enum Tag: UInt8 {
        case null = 0, number = 1, float = 2, text = 3, list = 5, bool = 9, dictionary = 11, long = 14, double = 15
    }

    // MARK: Reading

    /// Nil when the bytes are damaged or hold a kind of value we do not know.
    package init?(_ bytes: [UInt8]) {
        do throws(ByteReader.Truncated) {
            var reader = ByteReader(bytes)
            var (mark, section) = try Self.section(&reader)
            var texts = ByteReader([])
            if mark == Self.textMark {
                texts = section
                (mark, section) = try Self.section(&reader)
            }
            guard mark == Self.valueMark, let value = try Self.read(&section, texts) else { return nil }
            self = value
        } catch {
            return nil
        }
    }

    private static func section(_ reader: inout ByteReader) throws(ByteReader.Truncated) -> (UInt32, ByteReader) {
        let mark = UInt32(bigEndian: try reader.read()), size = UInt32(bigEndian: try reader.read())
        return (mark, ByteReader(try reader.take(Int(size))))
    }

    private static func read(_ reader: inout ByteReader, _ texts: ByteReader) throws(ByteReader.Truncated)
        -> WatchObject? {
        // Level by level. Members come after their parent, so going backwards finds every member finished.
        var values: [WatchObject] = [], parents: [(index: Int, first: Int, count: Int)] = []
        var due = 1, current = 0
        while true {
            for _ in 0..<due {
                guard let tag = Tag(rawValue: try reader.read()) else { return nil }
                var members = 0
                switch tag {
                case .null: values.append(.null)
                case .bool: values.append(.bool(try reader.read(UInt8.self) != 0))
                case .number: values.append(.number(Int32(bigEndian: try reader.read())))
                case .long: values.append(.long(Int64(bigEndian: try reader.read())))
                case .float: values.append(.float(Float(bitPattern: UInt32(bigEndian: try reader.read()))))
                case .double: values.append(.double(Double(bitPattern: UInt64(bigEndian: try reader.read()))))
                case .text: values.append(.text(try text(at: UInt32(bigEndian: try reader.read()), in: texts)))
                case .list, .dictionary:
                    values.append(tag == .list ? .list([]) : .dictionary([]))
                    members = Int(UInt32(bigEndian: try reader.read())) * (tag == .list ? 1 : 2)
                    // Each member takes a byte at least: a damaged count must not make us wait for billions.
                    guard members <= reader.remaining else { return nil }
                    parents.append((values.count - 1, 0, members))
                }
            }
            guard current < parents.count else { break }
            parents[current].first = values.count
            due = parents[current].count
            current += 1
        }
        for (index, first, count) in parents.reversed() {
            let members = values[first..<first + count]
            if case .list = values[index] {
                values[index] = .list(Array(members))
            } else {
                values[index] = .dictionary(stride(from: first, to: first + count, by: 2).map {
                    Entry(members[$0], members[$0 + 1])
                })
            }
        }
        return values.first
    }

    private static func text(at offset: UInt32, in texts: ByteReader) throws(ByteReader.Truncated) -> String {
        var reader = texts
        _ = try reader.take(Int(offset))
        let size = Int(UInt16(bigEndian: try reader.read()))
        return String(decoding: try reader.take(max(0, size - 1)), as: UTF8.self)
    }

    // MARK: Writing

    /// Texts longer than `longestText` are cut.
    package var bytes: [UInt8] {
        var texts: [UInt8] = [], places: [String: UInt32] = [:], values: [UInt8] = []
        var level = [self]
        // Members join the end of the queue, which gives the order of levels.
        var next = 0
        while next < level.count {
            switch level[next] {
            case .null: values.append(Tag.null.rawValue)
            case .bool(let value): values += [Tag.bool.rawValue, value ? 1 : 0]
            case .number(let value): values.append(.number, value)
            case .long(let value): values.append(.long, value)
            case .float(let value): values.append(.float, value.bitPattern)
            case .double(let value): values.append(.double, value.bitPattern)
            case .text(let text):
                let place = places[text] ?? UInt32(texts.count)
                if places.updateValue(place, forKey: text) == nil {
                    let utf8 = text.utf8.prefix(Self.longestText)
                    texts.append(little: UInt16(utf8.count + 1).byteSwapped)
                    texts += utf8
                    texts.append(0)
                }
                values.append(.text, place)
            case .list(let members):
                values.append(.list, UInt32(members.count))
                level += members
            case .dictionary(let entries):
                values.append(.dictionary, UInt32(entries.count))
                level += entries.flatMap { [$0.key, $0.value] }
            }
            next += 1
        }
        var out: [UInt8] = []
        for (mark, section) in [(Self.textMark, texts), (Self.valueMark, values)] where !section.isEmpty {
            out.append(little: mark.byteSwapped)
            out.append(little: UInt32(section.count).byteSwapped)
            out += section
        }
        return out
    }
}

private extension [UInt8] {
    mutating func append(_ tag: WatchObject.Tag, _ value: some FixedWidthInteger) {
        append(tag.rawValue)
        append(little: value.byteSwapped)
    }
}
