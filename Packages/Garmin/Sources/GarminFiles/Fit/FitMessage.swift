/// A field's content when its meaning is not known.
public enum FitValue: Equatable, Sendable {
    case integer(Int)
    case number(Double)
    case text(String)
    case list([FitValue?])
}

/// One data message, read on demand straight from the file's bytes.
public struct FitMessage: Sendable {
    private let bytes: [UInt8]
    private let definition: FitDefinition
    private let start: Int
    /// Seconds since the watch's epoch, from field 253 or the compressed header. Nil when the message has none.
    public let timestamp: UInt32?

    init(bytes: [UInt8], definition: FitDefinition, start: Int, timestamp: UInt32?) {
        self.bytes = bytes
        self.definition = definition
        self.start = start
        self.timestamp = timestamp
    }

    /// The message's number in the watch's catalogue.
    public var number: UInt16 { definition.number }

    public var fieldNumbers: [UInt8] { definition.fields.map(\.number) }

    /// A whole number (or a code). Nil when absent, marked invalid, or not a whole number.
    public func integer(_ field: UInt8, at element: Int = 0) -> Int? {
        guard let field = definition.field(field), !field.type.isFloat, field.type != .text else { return nil }
        return integer(field, at: element)
    }

    /// Any numeric field, divided by `scale` and then lowered by `offset`.
    public func number(_ field: UInt8, scale: Double = 1, offset: Double = 0, at element: Int = 0) -> Double? {
        guard let field = definition.field(field), field.type != .text else { return nil }
        guard let value = real(field, at: element) else { return nil }
        return value / scale - offset
    }

    /// Every element of an array field.
    public func integers(_ field: UInt8) -> [Int?] {
        guard let field = definition.field(field), !field.type.isFloat, field.type != .text else { return [] }
        return (0..<Int(field.size) / field.type.size).map { integer(field, at: $0) }
    }

    public func text(_ field: UInt8) -> String? {
        guard let field = definition.field(field), field.type == .text else { return nil }
        return text(field)
    }

    public func value(_ number: UInt8) -> FitValue? {
        guard let field = definition.field(number) else { return nil }
        if field.type == .text { return text(field).map(FitValue.text) }
        let count = Int(field.size) / field.type.size
        let elements = (0..<count).map { element -> FitValue? in
            if field.type.isFloat || field.type == .uint64 || field.type == .uint64z {
                return real(field, at: element).map(FitValue.number)
            }
            return integer(field, at: element).map(FitValue.integer)
        }
        if count > 1 { return elements.contains { $0 != nil } ? .list(elements) : nil }
        return elements.first ?? nil
    }

    /// Fields an app on the watch added. Their meaning is described elsewhere in the file, so they stay bytes.
    public var developerFields: [(developerIndex: UInt8, number: UInt8, bytes: ArraySlice<UInt8>)] {
        definition.developerFields.map {
            ($0.developerIndex, $0.number, bytes[start + Int($0.offset)..<start + Int($0.offset) + Int($0.size)])
        }
    }

    // MARK: Reading the bytes

    private func raw(_ field: FitDefinition.Field, at element: Int) -> UInt64? {
        let size = field.type.size
        guard element >= 0, (element + 1) * size <= Int(field.size) else { return nil }
        let position = start + Int(field.offset) + element * size
        let value = bytes.withUnsafeBytes { buffer -> UInt64 in
            switch size {
            case 1:
                return UInt64(buffer[position])
            case 2:
                let loaded = buffer.loadUnaligned(fromByteOffset: position, as: UInt16.self)
                return UInt64(definition.isBigEndian ? UInt16(bigEndian: loaded) : UInt16(littleEndian: loaded))
            case 4:
                let loaded = buffer.loadUnaligned(fromByteOffset: position, as: UInt32.self)
                return UInt64(definition.isBigEndian ? UInt32(bigEndian: loaded) : UInt32(littleEndian: loaded))
            default:
                let loaded = buffer.loadUnaligned(fromByteOffset: position, as: UInt64.self)
                return definition.isBigEndian ? UInt64(bigEndian: loaded) : UInt64(littleEndian: loaded)
            }
        }
        return value == field.type.invalid ? nil : value
    }

    private func integer(_ field: FitDefinition.Field, at element: Int) -> Int? {
        guard let value = raw(field, at: element) else { return nil }
        guard field.type.isSigned else { return Int(exactly: value) }
        let unused = 64 - field.type.size * 8
        return Int(Int64(bitPattern: value << unused) >> unused)
    }

    private func real(_ field: FitDefinition.Field, at element: Int) -> Double? {
        switch field.type {
        case .float32:
            return raw(field, at: element).map { Double(Float(bitPattern: UInt32(truncatingIfNeeded: $0))) }
        case .float64:
            return raw(field, at: element).map { Double(bitPattern: $0) }
        case .uint64, .uint64z:
            return raw(field, at: element).map { Double($0) }
        default:
            return integer(field, at: element).map { Double($0) }
        }
    }

    private func text(_ field: FitDefinition.Field) -> String? {
        let from = start + Int(field.offset)
        let content = bytes[from..<from + Int(field.size)].prefix { $0 != 0 }
        return content.isEmpty ? nil : String(decoding: content, as: UTF8.self)
    }
}
