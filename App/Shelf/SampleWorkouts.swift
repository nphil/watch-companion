import AppCore
import Foundation
import ScreenData
import WatchLink

/// Made-up workouts, for looking around and for pictures. The shelf and the model are the real ones; the watch is not.
enum SampleWorkouts {
    /// `held`: a workout stops at that share on its way, for a picture.
    @MainActor
    static func model(_ state: SampleWatch.State, held: Double? = nil) async -> ShelfModel<SavedWorkout> {
        let folder = URL.temporaryDirectory.appending(path: "sample-workouts", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let shelf = Shelf<SavedWorkout>(folder: folder)
        for workout in [ride, long, .intervals] { _ = await shelf.add(workout) }
        let link = SampleSendingLink(isAway: state == .away, held: held)
        let model = ShelfModel(shelf: shelf, link: link, files: WatchKind.all.compactMap(\.workouts).first) { _, _ in }
        link.heard = { [weak model] in model?.heard($0) }
        model.meet(serial: "sample")
        await model.reload()
        if held != nil, let first = model.items?.first { model.send(first.id) }
        return model
    }

    private static let long = Workout(name: "Long run", sport: .running, parts: [
        .step(Workout.Step(.warmUp, .distance(metres: 1609), .zone(2))),
        .step(Workout.Step(.go, .distance(metres: 6437), .pace(slow: 2.8, fast: 3.1))),
        .step(Workout.Step(.coolDown, .distance(metres: 805), .zone(1))),
    ])

    private static let ride = Workout(name: "Hill repeats", sport: .cycling, parts: [
        .step(Workout.Step(.warmUp, .time(seconds: 900), .zone(2))),
        .repeated(times: 4, steps: [Workout.Step(.go, .lap, .zone(4)), Workout.Step(.rest, .time(seconds: 180))]),
        .step(Workout.Step(.coolDown, .time(seconds: 600))),
    ])
}
