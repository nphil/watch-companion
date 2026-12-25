import Foundation
import Testing
import WatchData
@testable import WatchStore
@testable import ScreenData

struct RecordsTests {
    private func day(_ number: Int, steps: Int?, goal: Int? = 8000, heart: Int? = nil) -> DayRecord {
        DayRecord(day: LocalDay(daysSince1970: number), utcOffset: 0, asOf: 0, steps: steps, restingHeartRate: heart, stepGoal: goal)
    }

    private func records(_ groups: [RecordGroup], _ id: String) -> [String: PersonalRecord] {
        Dictionary(uniqueKeysWithValues: (groups.first { $0.id == id }?.records ?? []).map { ($0.label, $0) })
    }

    @Test func aStreakEndsAtAMissedOrShortDay() {
        // Across the leap day, then a day short, then a gap.
        let days = [19_780, 19_781, 19_782, 19_783].map { day($0, steps: 9000, heart: 50) }
            + [day(19_784, steps: 100, heart: 44), day(19_785, steps: 9000), day(19_787, steps: 20_000)]
        let found = records(Records.groups(rows: [], efforts: [], days: days, nights: []), "Days")
        #expect(found["Step goal streak"]?.value == .days(4) && found["Step goal streak"]?.day == 19_783)
        #expect(found["Most steps"]?.value == .steps(20_000))
        #expect(found["Lowest resting heart rate"]?.value == .heart(44))
    }

    @Test func theFirstToReachARecordKeepsIt() throws {
        let rows = [ActivityLogTests.row(200, sport: "running"), ActivityLogTests.row(100, sport: "running")]
        let efforts = [
            BestEffort(activity: rows[0].id, kind: .mile, value: 400), BestEffort(activity: rows[1].id, kind: .mile, value: 500),
            BestEffort(activity: rows[0].id, kind: .highest, value: 900),
        ]
        let found = records(Records.groups(rows: rows, efforts: efforts, days: [], nights: []), "Run")
        #expect(found["1 mile"]?.value == .race(400) && found["1 mile"]?.activity == rows[0])
        #expect(found["Highest point"]?.value == .height(900))
        #expect(found["Longest distance"]?.day == 100)
        #expect(found["Longest distance"]?.isNew(today: 129) == true && found["Longest distance"]?.isNew(today: 130) == false)
        #expect(found["5 km"] == nil)
    }

    @Test func nothingIsNothing() {
        #expect(Records.groups(rows: [], efforts: [], days: [], nights: []).isEmpty)
    }
}
