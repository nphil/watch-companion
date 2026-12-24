import ScreenData
import SwiftUI
import WatchData
import WatchLink

/// A workout as bars side by side: as wide as its share of the time, as high and as coloured as its effort.
struct ShapePicture: View {
    var bars: [Workout.Bar]

    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = bars.count > 24 ? 0.5 : 1.5
            var x: CGFloat = 0
            for bar in bars {
                let width: CGFloat = CGFloat(bar.share) * size.width
                let height: CGFloat = size.height * CGFloat(bar.effort) / 5
                let place = CGRect(x: x, y: size.height - height, width: max(width - gap, 1), height: height)
                context.fill(Path(roundedRect: place, cornerRadius: min(3, place.width / 2)),
                             with: .color(.effort(bar.effort)))
                x += width
            }
        }
        .accessibilityHidden(true)
    }
}

extension Color {
    /// 1 to 5.
    static func effort(_ level: Int) -> Color {
        switch level {
        case ...2: .quiet
        case 3: .steady
        case 4: .hard
        default: .heart
        }
    }
}

/// The sports a workout is made for.
struct WorkoutSport: Identifiable {
    var sport: Sport
    var name: String
    var symbol: String
    var id: Int { sport.rawValue }

    static let all = [
        WorkoutSport(sport: .running, name: "Run", symbol: Doing.running.symbol),
        WorkoutSport(sport: .cycling, name: "Ride", symbol: Doing.cycling.symbol),
        WorkoutSport(sport: .walking, name: "Walk", symbol: Doing.walking.symbol),
        WorkoutSport(sport: .hiking, name: "Hike", symbol: Doing.hiking.symbol),
        WorkoutSport(sport: .rowing, name: "Row", symbol: "figure.rower"),
        WorkoutSport(sport: .generic, name: "Other", symbol: Doing.other.symbol),
    ]

    /// A sport of a file that is none of these counts as the last.
    static func of(_ sport: Sport) -> WorkoutSport { all.first { $0.sport == sport } ?? all[all.count - 1] }
}

extension Workout.Step.Kind {
    var title: String {
        switch self {
        case .warmUp: "Warm up"
        case .go: "Go"
        case .recover: "Recover"
        case .rest: "Rest"
        case .coolDown: "Cool down"
        }
    }
}

extension Words {
    func length(_ length: Workout.Step.Length) -> String {
        switch length {
        case .time(let seconds): stepTime(seconds)
        case .distance(let metres): stepDistance(Double(metres))
        case .lap: "Lap button"
        }
    }

    /// Nil without one.
    func target(_ target: Workout.Step.Target) -> String? {
        switch target {
        case .free: nil
        case .zone(let zone): "Zone \(zone)"
        case .pace(let slow, let fast): paces(slow: slow, fast: fast)
        }
    }

    /// "48 min", "5.0 mi" for one that goes by distance, or "6 steps" when nothing adds up.
    func total(_ workout: Workout) -> String {
        if workout.isByDistance, let far = workout.distance { return distance(far.value) }
        if let time = workout.time { return estimate(time, length(time.value / 60)) }
        let count = workout.drawnOut.count
        return count == 1 ? "1 step" : "\(count) steps"
    }

    func estimate(_ total: Workout.Total, _ words: String) -> String {
        total.isEstimate ? "≈ \(words)" : words
    }
}
