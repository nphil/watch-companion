import Foundation
import WatchData
import WatchLink
import Testing
@testable import AppCore

struct WorkoutShelfTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func keepsWorkoutsAndWhichTheWatchHas() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf<SavedWorkout>(folder: folder)
        let id = await shelf.add(.intervals).id
        await shelf.want(id, true)
        await shelf.heard(.failed(id: id, .interrupted), on: "A")
        #expect(await Shelf<SavedWorkout>(folder: folder).items.map(\.isWanted) == [true])
        await shelf.heard(.sent(id: id), on: "A")
        await shelf.update(id, .intervals)
        #expect(await shelf.items[0].sentTo == "A", "nothing changed")
        var changed = Workout.intervals
        changed.name = "Hills"
        await shelf.update(id, changed)
        let saved = await Shelf<SavedWorkout>(folder: folder).items[0]
        #expect(saved.name == "Hills" && saved.sentTo == nil && saved.workout == changed)
        await shelf.heard(.failed(id: id, .silent(.piece)), on: "A")
        #expect(await shelf.items[0].failure == .silent)
        await shelf.remove(id)
        #expect(await Shelf<SavedWorkout>(folder: folder).items.isEmpty)
    }
}

struct WorkoutTotalTests {
    private func workout(_ parts: [Workout.Part], _ sport: Sport = .running) -> Workout {
        Workout(name: "", sport: sport, parts: parts)
    }

    @Test func addsUpWhatCanBeKnown() {
        let start = Workout.intervals
        #expect(start.time == Workout.Total(value: 2700, isEstimate: false) && start.distance == nil)
        #expect(start.stepCount == 5 && start.drawnOut.count == 12 && !start.isByDistance)
        let kilometre = Workout.Step(.go, .distance(metres: 1000), .pace(slow: 3, fast: 5))
        let far = workout([.repeated(times: 2, steps: [kilometre])])
        #expect(far.time == Workout.Total(value: 500, isEstimate: false) && far.distance?.value == 2000)
        #expect(far.isByDistance)
        let easy = workout([.step(Workout.Step(.go, .distance(metres: 1100), .zone(2)))], .cycling)
        #expect(easy.time == Workout.Total(value: 200, isEstimate: true) && easy.distance?.value == 1100)
        let paced = workout([.step(Workout.Step(.go, .time(seconds: 100), .pace(slow: 2, fast: 4)))])
        #expect(paced.distance?.value == 300)
        let open = workout([.step(Workout.Step(.go, .time(seconds: 100))), .step(Workout.Step(.rest, .lap))])
        #expect(open.time == nil && open.distance == nil)
    }

    @Test func drawsItsShape() {
        let bars = Workout.intervals.bars
        #expect(bars.count == 12 && abs(bars.map(\.share).reduce(0, +) - 1) < 1e-9)
        #expect(bars[0].share == 600.0 / 2700 && bars.map(\.effort).prefix(3) == [2, 4, 1])
    }
}

struct WorkoutOutlineTests {
    private typealias Step = Workout.Step

    private let a = Step(.warmUp, .lap), b = Step(.go, .lap), c = Step(.recover, .lap), d = Step(.coolDown, .lap)
    /// The rows: a, repeat, b, c, end, d.
    private var outline: WorkoutOutline {
        WorkoutOutline([.step(a), .repeated(times: 3, steps: [b, c]), .step(d)])
    }

    private func moved(_ from: Int, _ to: Int) -> [Workout.Part] {
        var outline = outline
        outline.move(from: from, to: to)
        return outline.parts
    }

    @Test func dragsStepsIntoAndOutOfARepeat() {
        #expect(moved(0, 3) == [.repeated(times: 3, steps: [b, a, c]), .step(d)])
        #expect(moved(5, 4) == [.step(a), .repeated(times: 3, steps: [b, c, d])])
        #expect(moved(5, 5) == outline.parts)
        #expect(moved(2, 0) == [.step(b), .step(a), .repeated(times: 3, steps: [c]), .step(d)])
        #expect(moved(3, 6) == [.step(a), .repeated(times: 3, steps: [b]), .step(d), .step(c)])
    }

    @Test func movesARepeatWholeAndNeverIntoAnother() {
        #expect(moved(1, 0) == [.repeated(times: 3, steps: [b, c]), .step(a), .step(d)])
        #expect(moved(1, 6) == [.step(a), .step(d), .repeated(times: 3, steps: [b, c])])
        #expect(moved(1, 3) == outline.parts)
        var two = WorkoutOutline([.repeated(times: 2, steps: [a]), .repeated(times: 4, steps: [b, c])])
        two.move(from: 0, to: 5)
        #expect(two.parts == [.repeated(times: 4, steps: [b, c]), .repeated(times: 2, steps: [a])])
        two.move(from: 4, to: 2)
        #expect(two.parts == [.repeated(times: 2, steps: [a]), .repeated(times: 4, steps: [b, c])])
    }

    @Test func dropsARepeatLeftWithoutSteps() {
        var outline = WorkoutOutline([.repeated(times: 2, steps: [b]), .step(d)])
        outline.move(from: 1, to: 4)
        #expect(outline.parts == [.step(d), .step(b)] && outline.rows.count == 2)
        outline = self.outline
        outline.remove(outline.rows[2].id)
        outline.remove(outline.rows[2].id)
        #expect(outline.parts == [.step(a), .step(d)] && outline.rows.count == 2)
        outline = self.outline
        outline.remove(outline.rows[1].id)
        #expect(outline.parts == [.step(a), .step(d)])
    }

    @Test func stopsAtTheMostStepsAWatchTakes() {
        var outline = WorkoutOutline(Array(repeating: .step(b), count: 47))
        #expect(outline.takesRepeat)
        outline.addStep()
        #expect(!outline.takesRepeat && outline.takesStep)
        outline.addRepeat()
        outline.addStep()
        outline.addStep()
        outline.addStep()
        #expect(!outline.takesStep && outline.parts.count == Workout.mostSteps)
    }
}
