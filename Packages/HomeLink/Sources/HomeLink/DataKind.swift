import WatchStore

/// What the person can keep away from Home Assistant.
public enum DataKind: String, CaseIterable, Codable, Sendable {
    /// Heart rate with energy and stress.
    case heart
    case sleep
    /// Steps and floors, with everything else that counts up over a day.
    case steps
    case activities
    case battery

    init(_ metric: Metric) {
        self = switch metric {
        case .heartRate, .stress, .bodyBattery, .respiration, .spo2: .heart
        case .solar, .battery: .battery
        case .steps, .floors, .activeCalories, .intensityMinutes, .distance, .utcOffset: .steps
        }
    }

    /// What Home Assistant is told the watch reports.
    var capabilities: [String] {
        switch self {
        case .heart: ["heart_rate", "stress", "body_battery", "respiration", "spo2", "resting_hr", "hrv"]
        case .sleep: ["sleep"]
        case .steps:
            ["steps_day", "floors_day", "active_kcal_day", "intensity_min_day", "distance_day", "step_goal",
             "total_kcal"]
        case .activities: ["activities"]
        case .battery: ["battery", "solar_intensity"]
        }
    }
}
