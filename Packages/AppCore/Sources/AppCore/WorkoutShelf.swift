import Foundation
import WatchData
import WatchLink

/// A workout as it is kept: whole, in the list.
public struct SavedWorkout: Shelved {
    public static let listName = "workouts"
    public static let fileEndings: [String] = []

    public var id: String
    public var workout: Workout
    public var isWanted = false
    public var sentTo: String?
    public var failure: ShelfFailure?

    public var name: String { workout.name }
}

extension Shelf where Item == SavedWorkout {
    @discardableResult
    public func add(_ workout: Workout) -> SavedWorkout {
        let saved = SavedWorkout(id: UUID().uuidString, workout: workout)
        insert(saved)
        return saved
    }

    /// The watch has the old one: it can go again.
    public func update(_ id: String, _ workout: Workout) {
        change(id) {
            guard $0.workout != workout else { return }
            ($0.workout, $0.sentTo, $0.failure) = (workout, nil, nil)
            // Nothing is left to send.
            if workout.parts.isEmpty { $0.isWanted = false }
        }
    }
}

extension Workout {
    /// What a new one starts as.
    public static var intervals: Workout {
        Workout(name: "Intervals", sport: .running, parts: [
            .step(Step(.warmUp, .time(seconds: 600))),
            .repeated(times: 5, steps: [
                Step(.go, .time(seconds: 180), .zone(4)),
                Step(.recover, .time(seconds: 120)),
            ]),
            .step(Step(.coolDown, .time(seconds: 600))),
        ])
    }
}
