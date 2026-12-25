import ScreenData
import SwiftUI
import UIKit

/// The colours of the design, out of the themes in use (`Look`).
extension Color {
    private static func look(_ role: Theme.Role) -> Color { Look.shared.color(role) }

    static var ground: Color { look(.ground) }
    static var panel: Color { look(.panel) }
    static var raised: Color { look(.raised) }
    static var well: Color { look(.well) }
    static var ink: Color { look(.ink) }
    static var ink2: Color { look(.ink2) }
    static var ink3: Color { look(.ink3) }
    static var accent: Color { look(.accent) }
    static var accentInk: Color { look(.accentInk) }
    /// The loudest one, for a hand or a mark.
    static var spark: Color { look(.spark) }
    static var heart: Color { look(.heart) }
    static var energy: Color { look(.energy) }
    static var energyFill: Color { look(.energyFill) }
    static var stress: Color { look(.stress) }
    static var sun: Color { look(.sun) }
    static var bad: Color { look(.bad) }
    static var route: Color { look(.route) }
    static var routeEdge: Color { look(.routeEdge) }
    static var edge: Color { line(0.1, 0.09) }
    static var hair: Color { line(0.11, 0.085) }
    /// Drawn where nothing was read, and the lines values stand on.
    static var faint: Color { line(0.22, 0.16) }

    private static func line(_ light: Double, _ dark: Double) -> Color {
        Color(Look.shared.light.hex(.line), Look.shared.dark.hex(.line), light, dark)
    }

    init(_ light: UInt32, _ dark: UInt32, _ lightAlpha: Double = 1, _ darkAlpha: Double = 1) {
        func color(_ hex: UInt32, _ alpha: Double) -> UIColor {
            UIColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
                    alpha: alpha)
        }
        let (a, b) = (color(light, lightAlpha), color(dark, darkAlpha))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? b : a })
    }

    /// How hard something was. The first also for what stands beside the chosen one.
    static var quiet: Color { look(.quiet) }
    static var steady: Color { look(.steady) }
    static var hard: Color { look(.hard) }

    /// The stages of a night, stronger for increased contrast.
    static var awake: Color { stage(.awake, .awakeStrong) }
    static var lightSleep: Color { stage(.light, .lightStrong) }
    static var dreaming: Color { stage(.dreaming, .dreamingStrong) }
    static var deepSleep: Color { stage(.deep, .deepStrong) }

    private static func stage(_ usual: Theme.Role, _ strong: Theme.Role) -> Color {
        let usual = UIColor(look(usual)), strong = UIColor(look(strong))
        return Color(uiColor: UIColor { traits in
            (traits.accessibilityContrast == .high ? strong : usual).resolvedColor(with: traits)
        })
    }
}

extension SleepStage {
    var color: Color {
        switch self {
        case .awake: .awake
        case .light: .lightSleep
        case .dreaming: .dreaming
        case .deep: .deepSleep
        }
    }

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
        case .easy: .quiet
        case .steady: .steady
        case .hard: .hard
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
