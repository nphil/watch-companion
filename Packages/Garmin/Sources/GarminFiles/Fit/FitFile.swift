import GarminLink

/// What was wrong with the bytes. Everything read before a problem is still there.
public struct FitIntegrity: Equatable, Sendable {
    /// A file's checksum does not match its content.
    public var checksumFailed = false
    /// The bytes end before the file does.
    public var isTruncated = false
    /// The content stopped making sense (not merely cut off).
    public var isDamaged = false
    /// Bytes after the last file that are not a file.
    public var trailingBytes = 0

    public var isIntact: Bool { !checksumFailed && !isTruncated && !isDamaged && trailingBytes == 0 }
}

/// The watch's file format: a header, definitions that describe the messages, the messages, a checksum.
/// Several files may follow one another. Reading never traps, whatever the bytes are.
public struct FitFile: Sendable {
    public struct NotFit: Error, Equatable {}

    private struct Record {
        var definition: Int32
        var start: Int32
        /// Zero stands for "none".
        var timestamp: UInt32
    }

    public let bytes: [UInt8]
    public private(set) var integrity = FitIntegrity()
    /// The checksum of each complete file in the bytes, as stored.
    public private(set) var checksums: [UInt16] = []
    private var definitions: [FitDefinition] = []
    private var records: [Record] = []

    public init(_ bytes: [UInt8]) throws(NotFit) {
        // Positions are kept in 32 bits; a watch file is a few megabytes at most.
        guard Self.headerSize(bytes, at: 0) != nil, bytes.count <= Int32.max else { throw NotFit() }
        self.bytes = bytes
        records.reserveCapacity(bytes.count / 24)
        var position = 0
        while position < bytes.count {
            guard let header = Self.headerSize(bytes, at: position) else {
                integrity.trailingBytes = bytes.count - position
                break
            }
            position = read(file: position, header: header)
        }
    }

    public var count: Int { records.count }

    public subscript(_ index: Int) -> FitMessage {
        let record = records[index]
        return FitMessage(
            bytes: bytes, definition: definitions[Int(record.definition)], start: Int(record.start),
            timestamp: record.timestamp == 0 ? nil : record.timestamp)
    }

    public var messages: some RandomAccessCollection<FitMessage> {
        records.indices.lazy.map { self[$0] }
    }

    public func messages(numbered number: UInt16) -> [FitMessage] {
        records.indices.compactMap { definitions[Int(records[$0].definition)].number == number ? self[$0] : nil }
    }

    private static func headerSize(_ bytes: [UInt8], at start: Int) -> Int? {
        guard bytes.count - start >= 12 else { return nil }
        let size = Int(bytes[start])
        guard size >= 12, bytes.count - start >= size, bytes[start + 8..<start + 12].elementsEqual(".FIT".utf8) else {
            return nil
        }
        return size
    }

    private func little(_ at: Int, _ count: Int) -> Int {
        (0..<count).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
    }

    /// Reads one file and returns where the next one would start.
    private mutating func read(file start: Int, header: Int) -> Int {
        let declaredEnd = start + header + little(start + 4, 4)
        let end = min(declaredEnd, bytes.count)
        var slots = [Int32](repeating: -1, count: 16)
        var last: UInt32 = 0
        var position = start + header

        while position < end {
            let head = bytes[position]
            position += 1
            let local: Int
            let isCompressed = head & 0x80 != 0
            if isCompressed {
                local = Int(head >> 5 & 3)
            } else {
                local = Int(head & 0x0F)
                if head & 0x40 != 0 {
                    guard let next = define(at: position, end: end, hasDeveloperFields: head & 0x20 != 0) else {
                        return stop(start, declaredEnd)
                    }
                    slots[local] = Int32(definitions.count - 1)
                    position = next
                    continue
                }
            }
            guard slots[local] >= 0 else { return stop(start, declaredEnd) }
            let definition = definitions[Int(slots[local])]
            guard definition.size <= end - position else { return stop(start, declaredEnd) }
            var timestamp: UInt32 = 0
            if isCompressed {
                // Five bits of seconds relative to the last full timestamp, rolling over every 32 seconds.
                if last != 0 {
                    let offset = UInt32(head & 0x1F)
                    last = last &+ ((offset &- last) & 0x1F)
                    timestamp = last
                }
            } else if definition.timestampOffset >= 0 {
                let value = UInt32(truncatingIfNeeded: little(position + definition.timestampOffset, 4))
                let full = definition.isBigEndian ? value.byteSwapped : value
                if full != UInt32.max {
                    last = full
                    timestamp = full
                }
            }
            records.append(Record(definition: slots[local], start: Int32(position), timestamp: timestamp))
            position += definition.size
        }

        guard declaredEnd + 2 <= bytes.count else {
            integrity.isTruncated = true
            return bytes.count
        }
        let stored = UInt16(little(declaredEnd, 2))
        checksums.append(stored)
        if Checksum.of(bytes[start..<declaredEnd]) != stored { integrity.checksumFailed = true }
        return declaredEnd + 2
    }

    /// The content cannot be followed any further: either the bytes were cut or they are wrong.
    private mutating func stop(_ start: Int, _ declaredEnd: Int) -> Int {
        if declaredEnd > bytes.count {
            integrity.isTruncated = true
        } else {
            integrity.isDamaged = true
            if declaredEnd + 2 <= bytes.count, Checksum.of(bytes[start..<declaredEnd]) != UInt16(little(declaredEnd, 2)) {
                integrity.checksumFailed = true
            }
        }
        return bytes.count
    }

    /// Reads a definition starting at `position` and returns where it ends, or nil when it does not fit.
    private mutating func define(at position: Int, end: Int, hasDeveloperFields: Bool) -> Int? {
        guard end - position >= 5, bytes[position + 1] <= 1 else { return nil }
        let isBigEndian = bytes[position + 1] == 1
        let raw = UInt16(little(position + 2, 2))
        let fieldCount = Int(bytes[position + 4])
        var at = position + 5
        guard end - at >= fieldCount * 3 else { return nil }
        var fields: [FitDefinition.Field] = []
        fields.reserveCapacity(fieldCount)
        var size = 0
        for _ in 0..<fieldCount {
            let length = bytes[at + 1]
            var type = BaseType(rawValue: bytes[at + 2] & 0x1F) ?? .byte
            // A length that is not a whole number of values can only be shown as bytes.
            if Int(length) % type.size != 0 { type = .byte }
            fields.append(.init(number: bytes[at], size: length, type: type, offset: UInt32(size)))
            size += Int(length)
            at += 3
        }
        var developerFields: [FitDefinition.DeveloperField] = []
        if hasDeveloperFields {
            guard end - at >= 1 else { return nil }
            let count = Int(bytes[at])
            at += 1
            guard end - at >= count * 3 else { return nil }
            for _ in 0..<count {
                developerFields.append(.init(
                    number: bytes[at], size: bytes[at + 1], developerIndex: bytes[at + 2], offset: UInt32(size)))
                size += Int(bytes[at + 1])
                at += 3
            }
        }
        definitions.append(FitDefinition(
            number: isBigEndian ? raw.byteSwapped : raw, isBigEndian: isBigEndian, fields: fields,
            developerFields: developerFields, size: size))
        return at
    }
}
