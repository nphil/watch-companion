import AppCore
import Diagnostics
import Foundation
import WatchLink

extension ShelfModel where Item == SavedWorkout {
    /// `files` is nil for a brand whose watches take no workouts.
    convenience init(shelf: Shelf<SavedWorkout>, link: any SendingLink, files: WorkoutFiles?,
                     note: @escaping (String, LogLevel) -> Void) {
        let make = files.map { files in
            { @Sendable (id: String) in await Self.make(id, from: shelf, files) }
        }
        self.init(.workout, shelf: shelf, link: link, make: make, note: note)
    }

    @concurrent
    private static func make(_ id: String, from shelf: Shelf<SavedWorkout>, _ files: WorkoutFiles) async -> MadeFile? {
        guard let workout = await shelf.items.first(where: { $0.id == id })?.workout, !workout.parts.isEmpty else {
            return nil
        }
        return MadeFile(bytes: files.write(workout, .now), holds: "\(workout.stepCount) steps")
    }

    func add(_ workout: Workout) async {
        await show(added: await shelf.add(workout).id)
    }

    /// Kept at once.
    func edit(_ id: String, _ workout: Workout) {
        guard let i = items?.firstIndex(where: { $0.id == id }), items?[i].workout != workout else { return }
        // At once for the page, which would otherwise show the old one for a moment.
        items?[i].workout = workout
        items?[i].sentTo = nil
        items?[i].failure = nil
        change(id) { await $0.update(id, workout) }
    }
}
