/// The layout of the data messages that follow: which fields, where, in which byte order.
final class FitDefinition: Sendable {
    struct Field: Sendable {
        var number: UInt8
        var size: UInt8
        /// Unknown types are read as plain bytes.
        var type: BaseType
        var offset: UInt32
    }

    struct DeveloperField: Sendable {
        var number: UInt8
        var size: UInt8
        var developerIndex: UInt8
        var offset: UInt32
    }

    let number: UInt16
    let isBigEndian: Bool
    let fields: [Field]
    let developerFields: [DeveloperField]
    /// Bytes of one data message, without its header byte.
    let size: Int
    /// Position in `fields` plus one for each possible field number, zero when the field is not there.
    private let index: [UInt8]
    /// Where the timestamp (field 253, four bytes) sits, or -1.
    let timestampOffset: Int

    init(number: UInt16, isBigEndian: Bool, fields: [Field], developerFields: [DeveloperField], size: Int) {
        self.number = number
        self.isBigEndian = isBigEndian
        self.fields = fields
        self.developerFields = developerFields
        self.size = size
        var index = [UInt8](repeating: 0, count: 256)
        for (position, field) in fields.enumerated() { index[Int(field.number)] = UInt8(truncatingIfNeeded: position + 1) }
        self.index = index
        let timestamp = fields.first { $0.number == 253 && $0.size == 4 && $0.type == .uint32 }
        timestampOffset = timestamp.map { Int($0.offset) } ?? -1
    }

    func field(_ number: UInt8) -> Field? {
        let position = Int(index[Int(number)])
        return position == 0 ? nil : fields[position - 1]
    }
}
