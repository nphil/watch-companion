import ScreenData
import SwiftUI

extension TrendMeasure {
    /// The body first, then what it did.
    static let shown: [TrendMeasure] = [
        .restingHeart, .hrv, .sleep, .sleepScore, .energy, .stress, .steps, .activeMinutes, .load, .vo2Max, .activityTime,
        .activityDistance, .activityClimb, .calories, .floors, .breathing, .oxygen,
    ]

    var title: String {
        switch self {
        case .restingHeart: "Resting heart rate"
        case .hrv: "HRV"
        case .sleep: "Sleep"
        case .sleepScore: "Sleep score"
        case .energy: "Energy"
        case .stress: "Stress"
        case .steps: "Steps"
        case .activeMinutes: "Intensity minutes"
        case .load: "Training load"
        case .vo2Max: "VO2 max"
        case .activityTime: "Weekly time"
        case .activityDistance: "Weekly distance"
        case .activityClimb: "Weekly climb"
        case .calories: "Calories"
        case .floors: "Floors"
        case .breathing: "Breathing"
        case .oxygen: "Blood oxygen"
        }
    }

    var tone: Color {
        switch self {
        case .restingHeart, .hrv: .heart
        case .sleep, .sleepScore: .lightSleep
        case .energy: .energy
        case .stress: .stress
        case .steps, .activeMinutes, .calories, .floors: .sun
        case .load, .vo2Max, .activityTime, .activityDistance, .activityClimb: .accent
        case .breathing, .oxygen: .dreaming
        }
    }

    /// What is counted stands on the ground as a bar; energy hangs from its highest to its lowest.
    var isBar: Bool { [.steps, .activeMinutes, .calories, .floors].contains(self) }

    /// How finely a stretch of so many months is drawn.
    func step(_ count: Int) -> TrendStep {
        if count == 1 { return self == .load ? .week : .day }
        return count > 14 ? .month : .week
    }
}

extension TrendPart.Kind {
    var title: String {
        switch self {
        case .stage(let stage): stage.title
        case .sport(let sport): sport.kind
        }
    }

    var color: Color {
        switch self {
        case .stage(let stage): stage.color
        case .sport(let sport): sport.logColor
        }
    }
}

extension Words {
    /// A value with its unit smaller beside it: "52 bpm", "7 h 12 m"; energy from its lowest to its highest.
    func text(_ value: Double, lowest: Double? = nil, of measure: TrendMeasure, unit: Font) -> Text {
        if let lowest { return Text("\(number(lowest)) to \(number(value))") }
        return figures(value, of: measure).enumerated().reduce(Text(verbatim: "")) { text, part in
            let (number, unitName) = part.element
            let name = Text(unitName).font(unit).fontWeight(.regular).foregroundStyle(Color.ink2)
            let space = part.offset > 0 ? "\u{A0}" : "", gap = unitName.isEmpty || unitName == "%" ? "" : "\u{A0}"
            return Text("\(text)\(space)\(number)\(gap)\(name)")
        }
    }

    func spoken(_ value: Double, lowest: Double? = nil, of measure: TrendMeasure) -> String {
        lowest.map { "\(number($0)) to \(number(value))" } ?? self.value(value, of: measure, spoken: true)
    }

    /// "November 2025"; the running month by its days, "Dec 1 to Dec 22".
    func title(of month: Int, in history: TrendHistory) -> String {
        let shown: TrendMonth = history.months[month]
        return month == history.months.count - 1 ? dates(shown.days) : self.month(shown.id % 12, of: shown.year)
    }

    /// "Nov 2025".
    func name(of month: Int, in history: TrendHistory) -> String {
        let shown: TrendMonth = history.months[month]
        return "\(self.month(shown.days.lowerBound)) \(shown.year)"
    }

    func dates(_ days: ClosedRange<Int>) -> String {
        days.count == 1 ? date(days.lowerBound) : "\(date(days.lowerBound)) to \(date(days.upperBound))"
    }
}
