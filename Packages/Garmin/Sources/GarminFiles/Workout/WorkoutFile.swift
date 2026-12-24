import Foundation
import WatchData
import WatchLink

/// A FIT workout, the file a watch leads through planned training by. Messages and fields as the FIT SDK's profile
/// names them.
public enum WorkoutFile {
    private static let fileType = 5
    /// The capability the profile calls "tcx": a workout made elsewhere.
    private static let custom = 32

    private enum Number {
        static let fileIdentity: UInt16 = 0, workout: UInt16 = 26, step: UInt16 = 27
    }

    private enum Duration {
        static let time = 0, distance = 1, lap = 5, repeatSteps = 6
    }

    private enum Aim {
        static let speed = 0, heartRate = 1, open = 2
    }

    /// The kinds of step in the order of the profile's numbers of intensity.
    private static let intensities: [Workout.Step.Kind] = [.go, .rest, .warmUp, .coolDown, .recover]

    public static func write(_ workout: Workout, created: Date) -> [UInt8] {
        var fit = FitBuilder()
        let start = Int((created.timeIntervalSince1970 - WatchTime.unixEpochOffset).rounded())
        fit.message(Number.fileIdentity, [.enumeration(0, fileType), .uint16(1, 255), .uint16(2, 0), .uint32z(3, 1),
                                          .uint32(4, start)])
        fit.message(Number.workout, [.enumeration(4, workout.sport.rawValue), .uint32z(5, custom),
                                     .uint16(6, workout.stepCount), .name(8, workout.name, or: "Workout")])
        var index = 0
        func add(name: String, duration: (type: Int, value: Int), aim: (type: Int, value: Int, low: Int, high: Int),
                 intensity: Int?) {
            fit.message(Number.step, [
                .uint16(254, index), .text(0, name, size: 12), .enumeration(1, duration.type),
                .uint32(2, duration.value), .enumeration(3, aim.type), .uint32(4, aim.value), .uint32(5, aim.low),
                .uint32(6, aim.high), .enumeration(7, intensity),
            ])
            index += 1
        }
        func add(_ step: Workout.Step) {
            let duration = switch step.length {
            case .time(let seconds): (Duration.time, seconds * 1000)
            case .distance(let metres): (Duration.distance, metres * 100)
            case .lap: (Duration.lap, 0)
            }
            let aim = switch step.target {
            case .free: (Aim.open, 0, 0, 0)
            case .zone(let zone): (Aim.heartRate, zone, 0, 0)
            case .pace(let slow, let fast):
                (Aim.speed, 0, Int((slow * 1000).rounded()), Int((fast * 1000).rounded()))
            }
            add(name: word(step.kind), duration: duration, aim: aim, intensity: intensities.firstIndex(of: step.kind))
        }
        for part in workout.parts {
            switch part {
            case .step(let step): add(step)
            case .repeated(let times, let steps):
                let first = index
                steps.forEach(add)
                add(name: "", duration: (Duration.repeatSteps, first), aim: (Aim.open, times, 0, 0), intensity: nil)
            }
        }
        return fit.file()
    }

    /// Whether this says it is a workout, readable or not.
    public static func isWorkout(_ bytes: [UInt8]) -> Bool {
        (try? FitFile(bytes))?.messages(numbered: Number.fileIdentity).first?.integer(0) == fileType
    }

    /// The workout in a file. Nil for anything else, for one that is not whole, and for one that holds what a
    /// `Workout` cannot: other ways to end a step, repeats in repeats, too many steps. A target it does not know
    /// (power, cadence) is left out.
    public static func read(_ bytes: [UInt8]) -> Workout? {
        guard let file = try? FitFile(bytes), file.integrity.isIntact,
              file.messages(numbered: Number.fileIdentity).first?.integer(0) == fileType else { return nil }
        // Each with the number of its first step, which is what a repeat names.
        var parts: [(first: Int, part: Workout.Part)] = []
        for (i, message) in file.messages(numbered: Number.step).enumerated() {
            let number = message.integer(254) ?? i, value = message.integer(2) ?? 0
            let length: Workout.Step.Length
            switch message.integer(1) {
            case Duration.time: length = .time(seconds: (value + 500) / 1000)
            case Duration.distance: length = .distance(metres: (value + 50) / 100)
            case Duration.lap: length = .lap
            case Duration.repeatSteps:
                guard let from = parts.firstIndex(where: { $0.first == value }),
                      let times = message.integer(4), times > 0 else { return nil }
                var steps: [Workout.Step] = []
                for part in parts[from...] {
                    guard case .step(let step) = part.part else { return nil }
                    steps.append(step)
                }
                // Once is no repeat: the steps stay as they are.
                if times >= Workout.times.lowerBound {
                    let times = min(times, Workout.times.upperBound)
                    parts.replaceSubrange(from..., with: [(value, .repeated(times: times, steps: steps))])
                }
                continue
            default: return nil
            }
            let kind = message.integer(7).flatMap { intensities.indices.contains($0) ? intensities[$0] : nil } ?? .go
            parts.append((number, .step(Workout.Step(kind, length, target(message)))))
        }
        let course = file.messages(numbered: Number.workout).first
        let workout = Workout(name: course?.text(8) ?? "", sport: course?.integer(4).map(Sport.init) ?? .generic,
                              parts: parts.map(\.part))
        return parts.isEmpty || workout.stepCount > Workout.mostSteps ? nil : workout
    }

    private static func target(_ step: FitMessage) -> Workout.Step.Target {
        let value = step.integer(4) ?? 0
        switch step.integer(3) {
        case Aim.heartRate where (1...5).contains(value): return .zone(value)
        case Aim.speed where value == 0:
            guard let low = step.integer(5), let high = step.integer(6), low > 0, high > 0 else { return .free }
            return .pace(slow: Double(min(low, high)) / 1000, fast: Double(max(low, high)) / 1000)
        default: return .free
        }
    }

    /// What the watch may show beside a step.
    private static func word(_ kind: Workout.Step.Kind) -> String {
        switch kind {
        case .warmUp: "Warm up"
        case .go: "Go"
        case .recover: "Recover"
        case .rest: "Rest"
        case .coolDown: "Cool down"
        }
    }
}
