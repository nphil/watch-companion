/// The number formats a field can have. The raw value is the low five bits of the type byte in a definition.
public enum BaseType: UInt8, Sendable, CaseIterable {
    case enumeration, int8, uint8, int16, uint16, int32, uint32, text, float32, float64, uint8z, uint16z, uint32z, byte
    case int64, uint64, uint64z

    public var size: Int {
        switch self {
        case .enumeration, .int8, .uint8, .text, .uint8z, .byte: 1
        case .int16, .uint16, .uint16z: 2
        case .int32, .uint32, .float32, .uint32z: 4
        case .float64, .int64, .uint64, .uint64z: 8
        }
    }

    /// The bit pattern that means "no value". The "z" types use zero, the others (nearly) all ones.
    public var invalid: UInt64 {
        switch self {
        case .enumeration, .uint8, .byte: 0xFF
        case .int8: 0x7F
        case .int16: 0x7FFF
        case .uint16: 0xFFFF
        case .int32: 0x7FFF_FFFF
        case .uint32, .float32: 0xFFFF_FFFF
        case .int64: 0x7FFF_FFFF_FFFF_FFFF
        case .float64, .uint64: 0xFFFF_FFFF_FFFF_FFFF
        case .text, .uint8z, .uint16z, .uint32z, .uint64z: 0
        }
    }

    var isSigned: Bool {
        switch self {
        case .int8, .int16, .int32, .int64: true
        default: false
        }
    }

    var isFloat: Bool { self == .float32 || self == .float64 }
}
