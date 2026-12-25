import Testing
import WatchLink
@testable import AppCore

struct WorkoutWishTests {
    private typealias Step = Workout.Step

    private static func min(_ minutes: Double) -> Workout.Step.Length { .time(seconds: Int(minutes * 60)) }

    @Test(arguments: [
        "10 min warm up, 5 x 3 min hard with 2 min easy, cool down 10 min",
        "Warm up for ten minutes, then 5 x 3 minutes hard, 2 minutes jog and then 10 minutes cool down.",
        "warm up 10', 5x3' fast / 2' recovery, 10' cooldown",
        "10 min warm up; 5 x (3 min hard, 2 min easy); 10 min cool down",
        "10 min warm-up, 3 min hard, 2 min easy, 5 times, 10 min cool-down",
    ])
    func theSameWorkoutInManyWords(text: String) throws {
        let workout = try #require(Workout(text))
        #expect(workout.parts == [
            .step(Step(.warmUp, Self.min(10))),
            .repeated(times: 5, steps: [Step(.go, Self.min(3), .zone(4)), Step(.recover, Self.min(2))]),
            .step(Step(.coolDown, Self.min(10))),
        ])
        #expect(workout.sport == .running && workout.name == "5 x 3 min")
    }

    @Test func distancesAndRests() throws {
        let workout = try #require(Workout("8 x 400m sprint, 90 sec rest"))
        #expect(workout.parts == [
            .repeated(times: 8, steps: [Step(.go, .distance(metres: 400), .zone(5)), Step(.rest, .time(seconds: 90))]),
        ])
        #expect(workout.name == "8 x 400 m")
        #expect(Workout("3 x 1 mile with 2 min rest between")?.name == "3 x 1 mi")
        #expect(Workout("run 5k easy")?.parts == [.step(Step(.go, .distance(metres: 5000), .zone(2)))])
    }

    @Test func pacesAndZones() throws {
        let workout = try #require(Workout("20 min at 8:00 /mi, 30 minutes zone 2"))
        guard case .step(let first) = workout.parts[0], case .pace(let slow, let fast) = first.target else {
            Issue.record("no pace")
            return
        }
        #expect(first.length == Self.min(20) && abs(1609.344 / slow - 490) < 0.1 && abs(1609.344 / fast - 470) < 0.1)
        #expect(workout.parts[1] == .step(Step(.go, Self.min(30), .zone(2))))
        let range = try #require(Workout("3 km 4:50-5:10 per km"))
        guard case .step(let step) = range.parts[0], case .pace(let low, let high) = step.target else {
            Issue.record("no pace")
            return
        }
        #expect(abs(1000 / low - 310) < 0.1 && abs(1000 / high - 290) < 0.1 && step.length == .distance(metres: 3000))
    }

    @Test func otherSports() {
        #expect(Workout("1 hour easy bike ride")?.sport == .cycling && Workout("1 hour easy bike ride")?.name == "Ride 1 h")
        #expect(Workout("45 minute walk")?.sport == .walking)
        #expect(Workout("run 5 min, walk 1 min, 6 times")?.sport == .running)
        #expect(Workout("4 x 500 metres row, 1:30 rest")?.sport == .rowing)
    }

    /// Without a length a warm-up ends with the button; nothing is made up.
    @Test func whatIsNotSaidIsNotInvented() {
        #expect(Workout("warm up, 20 min steady")?.parts == [.step(Step(.warmUp, .lap)), .step(Step(.go, Self.min(20), .zone(3)))])
    }

    /// Better nothing than a wrong workout.
    @Test(arguments: ["", "intervals", "something hard", "5 x", "200 x 1 min", "run 10 laps of 7", "5 x 3 min in 4 gear",
                      "2 x 2 x 3 min"])
    func whatIsNotUnderstoodIsNoWorkout(text: String) { #expect(Workout(text) == nil) }

    @Test func aNumberOfStepsTheWatchDoesNotTake() {
        #expect(Workout(Array(repeating: "1 min hard", count: 51).joined(separator: ", ")) == nil)
    }
}
