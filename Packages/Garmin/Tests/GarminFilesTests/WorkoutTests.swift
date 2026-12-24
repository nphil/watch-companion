import Foundation
import GarminLink
import Testing
import WatchData
import WatchLink
@testable import GarminFiles

struct WorkoutFileTests {
    private static let created = Date(timeIntervalSince1970: 1_780_000_000)

    private static let every = Workout(name: "Mixed", sport: .running, parts: [
        .step(Workout.Step(.warmUp, .time(seconds: 600))),
        .repeated(times: 5, steps: [
            Workout.Step(.go, .distance(metres: 400), .pace(slow: 3.5, fast: 4)),
            Workout.Step(.recover, .time(seconds: 90), .zone(2)),
        ]),
        .step(Workout.Step(.rest, .lap)),
        .repeated(times: 99, steps: [Workout.Step(.go, .time(seconds: 30), .zone(5))]),
        .step(Workout.Step(.coolDown, .distance(metres: 1609), .zone(1))),
    ])

    @Test func comesBackAsItWas() {
        for sport in [Sport.running, .cycling, .walking, .hiking, .rowing, .generic] {
            var workout = Self.every
            workout.sport = sport
            let bytes = WorkoutFile.write(workout, created: Self.created)
            #expect(WorkoutFile.read(bytes) == workout && WorkoutFile.isWorkout(bytes))
        }
    }

    /// The order and the numbers of the FIT SDK's profile: a repeat follows its steps and names the first.
    @Test func followsTheProfile() throws {
        let file = try FitFile(WorkoutFile.write(Self.every, created: Self.created))
        #expect(file.integrity.isIntact)
        #expect(file.messages.map(\.number) == [0, 26] + Array(repeating: 27, count: 8))
        #expect(file.messages(numbered: 0).first?.integer(0) == 5)
        let head = try #require(file.messages(numbered: 26).first)
        #expect(head.integer(5) == 32 && head.integer(6) == 8 && head.text(8) == "Mixed")
        let steps = file.messages(numbered: 27)
        #expect(steps.map { $0.integer(254) } == Array(0..<8))
        #expect(steps.map { $0.integer(1) } == [0, 1, 0, 6, 5, 0, 6, 1])
        #expect(steps[3].integer(2) == 1 && steps[3].integer(4) == 5)
        #expect(steps[6].integer(2) == 5 && steps[6].integer(4) == 99)
        #expect(steps[1].integer(2) == 40_000 && steps[1].integer(5) == 3500 && steps[1].integer(6) == 4000)
        #expect(steps[2].integer(2) == 90_000 && steps[2].integer(3) == 1 && steps[2].integer(4) == 2)
        #expect([0, 1, 2, 4, 7].map { steps[$0].integer(7) } == [2, 0, 4, 1, 3])
    }

    @Test func holdsAsManyStepsAsAWatchTakesAndNoMore() {
        var workout = Self.every
        workout.parts = Array(repeating: .step(Workout.Step(.go, .lap)), count: 50)
        #expect(WorkoutFile.read(WorkoutFile.write(workout, created: Self.created)) == workout)
        workout.parts.append(.step(Workout.Step(.go, .lap)))
        #expect(WorkoutFile.read(WorkoutFile.write(workout, created: Self.created)) == nil)
    }

    @Test(arguments: [("Fjällweg – 2 🥾 Łódź", "Fjällweg - 2 Lódz"), ("🥾🥾", "Workout"), ("", "Workout"),
                      (String(repeating: "x", count: 80), String(repeating: "x", count: 31))])
    func namesAreThoseAWatchCanShow(name: String, shown: String) {
        var workout = Self.every
        workout.name = name
        #expect(WorkoutFile.read(WorkoutFile.write(workout, created: Self.created))?.name == shown)
    }

    @Test func refusesWhatIsNotAWholeWorkout() {
        let good = WorkoutFile.write(Self.every, created: Self.created)
        #expect(WorkoutFile.read(Array(good.dropLast(5))) == nil)
        #expect(WorkoutFile.read([]) == nil && !WorkoutFile.isWorkout([1, 2, 3]))
        let course = CourseFile.write(Route(name: "a", points: CourseTests.line(10)), created: Self.created).bytes
        #expect(WorkoutFile.read(course) == nil && !WorkoutFile.isWorkout(course))
        #expect(CourseFile.read(good) == nil)
    }
}
