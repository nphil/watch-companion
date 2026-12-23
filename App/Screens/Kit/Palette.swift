import ScreenData
import SwiftUI
import UIKit

/// The colours of the design, dark and light (design/tokens.css).
extension Color {
    static let ground = Color(0xFAF4ED, 0x191724)
    static let panel = Color(0xFFFCF8, 0x23202F)
    static let raised = Color(0xF3EAE3, 0x2E2A3D)
    static let well = Color(0xEFE6DF, 0x121019)
    static let edge = Color(0x49375A, 0xFFFFFF, 0.10, 0.09)
    static let hair = Color(0x49375A, 0xFFFFFF, 0.11, 0.085)
    static let ink = Color(0x1F1A2A, 0xF2EFF6)
    static let ink2 = Color(0x575068, 0xB9B4C8)
    static let ink3 = Color(0x6A627C, 0x9D98B0)
    static let accent = Color(0x6B5794, 0xA79BF5)
    static let accentInk = Color(0xFFFFFF, 0x17131F)
    static let heart = Color(0xB4506C, 0xEB6F92)
    static let energy = Color(0x2F7C93, 0x9CCFD8)
    static let energyFill = Color(0xC3D8DC, 0x24344A)
    static let stress = Color(0xB5603F, 0xF0A98C)
    static let sun = Color(0xB06A0C, 0xF6C177)
    static let bad = Color(0xA8435F, 0xEB6F92)
    /// Drawn where nothing was read, and the lines values stand on.
    static let faint = Color(0x49375A, 0xFFFFFF, 0.22, 0.16)
    static let route = Color(0xA8435F, 0xF6C177)
    static let routeEdge = Color(0xFFFCF8, 0x191724)

    init(_ light: UInt32, _ dark: UInt32, _ lightAlpha: Double = 1, _ darkAlpha: Double = 1) {
        func color(_ hex: UInt32, _ alpha: Double) -> UIColor {
            UIColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
                    alpha: alpha)
        }
        let (a, b) = (color(light, lightAlpha), color(dark, darkAlpha))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? b : a })
    }

    static let stages = [Color(0xC87650, 0xF0A98C), Color(0x9281B7, 0x776C98), Color(0x8163B4, 0xC4A7E7),
                         Color(0x46367F, 0x8F7FF0)]
}

extension SleepStage {
    var color: Color { .stages[rawValue] }

    var title: String {
        switch self {
        case .awake: "Awake"
        case .light: "Light"
        case .dreaming: "REM"
        case .deep: "Deep"
        }
    }

    var state: String { self == .awake ? "Awake" : "\(title) sleep" }
}

extension Effort {
    var color: Color {
        switch self {
        case .easy: .stages[1]
        case .steady: .stages[2]
        case .hard: .stages[0]
        case .veryHard: .heart
        }
    }

    var title: String {
        switch self {
        case .easy: "Easy"
        case .steady: "Steady"
        case .hard: "Hard"
        case .veryHard: "Very hard"
        }
    }
}

extension Measure {
    var color: Color {
        switch self {
        case .heart: .heart
        case .energy: .energy
        case .stress: .stress
        case .steps: .accent
        }
    }

    var title: String { rawValue.capitalized }
    var unit: String { self == .heart ? "bpm" : rawValue }

    var symbol: String {
        switch self {
        case .heart: "heart"
        case .energy: "bolt"
        case .stress: "wind"
        case .steps: "shoeprints.fill"
        }
    }
}

extension Doing {
    var symbol: String {
        switch self {
        case .hiking: "mountain.2"
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .strength: "dumbbell"
        case .other: "figure.mixed.cardio"
        }
    }

    var title: String { self == .other ? "Activity" : rawValue.capitalized }
}
