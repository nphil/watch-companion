import SwiftUI

/// One colour theme: all its colours, what is drawn behind the clock, and how strongly the two lights there shine.
struct Theme: Identifiable, Sendable {
    var id: String
    var name: String
    var isDark: Bool
    var motif: Motif
    var lift: Double
    /// One for each `Role`, as 0xRRGGBB.
    var colors: [UInt32]

    static func named(_ id: String) -> Theme? { all.first { $0.id == id } }

    func hex(_ role: Role) -> UInt32 { colors[role.rawValue] }

    /// The colour as it is, whether iOS is dark or light: for a picture of this theme.
    func color(_ role: Role, _ opacity: Double = 1) -> Color {
        let hex = hex(role)
        return Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
                     opacity: opacity)
    }

    /// Lines that values stand on, and where nothing was read.
    var faint: Color { color(.line, isDark ? 0.16 : 0.22) }
    var edge: Color { color(.line, isDark ? 0.09 : 0.1) }
    var shade: Color { isDark ? .black.opacity(0.34) : color(.ink, 0.14) }

    /// For words on one of its colours.
    func ink(on role: Role) -> Color {
        func light(_ shift: UInt32) -> Double {
            let value = Double(hex(role) >> shift & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * light(16) + 0.7152 * light(8) + 0.0722 * light(0) > 0.21 ? .black.opacity(0.88) : .white
    }
}

extension Theme: Equatable {
    static func == (a: Theme, b: Theme) -> Bool { a.id == b.id }
}
