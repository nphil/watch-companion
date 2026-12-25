import Foundation
import Testing
@testable import ScreenData

/// All measures over all months: the columns, the usual of each, and what a finger looks up.
struct TrendHistoryTests {
    static func course(_ measure: TrendMeasure, _ count: Int, _ value: (Int) -> Double?) throws -> (TrendCourse, [TrendMonth]) {
        let days = 20_000...20_000 + count - 1
        let values = (0..<count).compactMap { i in value(i).map { TrendValue(day: 20_000 + i, value: $0) } }
        var course = try #require(TrendCourse(measure, days: days, values: values))
        let months = TrendMonth.all(days)
        course.mark(months)
        return (course, months)
    }

    @Test func aYoungMonthStaysWithTheOneBefore() {
        // January 1, 2024 is day 19723.
        let first = 19_723
        #expect(TrendMonth.all(first + 9...first + 40).map(\.days) == [first + 9...first + 40])
        let two = TrendMonth.all(first + 9...first + 45)
        #expect(two.map(\.days) == [first + 9...first + 30, first + 31...first + 45] && two.map(\.id) == [2024 * 12, 2024 * 12 + 1])
        #expect(TrendMonth.all(first...first + 2).count == 1)
    }

    @Test func aMonthIsComparedWithTheYearBeforeIt() throws {
        var random = Random(seed: 3)
        let (heart, months) = try Self.course(.restingHeart, 600) { (300..<330).contains($0) ? 56 : 50 + TrendsTests.noise(&random) }
        let shifted = try #require(months.firstIndex { $0.days.contains(20_315) })
        // The month holding most of the shift stands out; the one before does not, and the first has no usual.
        #expect(heart.marks[shifted]?.isReal == true && (heart.marks[shifted]?.change ?? 0) > 2)
        #expect(heart.marks[shifted - 2]?.isReal == false && heart.marks[0]?.change == nil)
        #expect(heart.marks.compactMap(\.self).filter(\.isReal).count <= 3)
    }

    @Test func gapsStayGaps() throws {
        let (heart, months) = try Self.course(.restingHeart, 200) { (60..<130).contains($0) ? nil : 50 }
        #expect(heart.marks.contains(nil) && heart.average(20_070...20_080) == nil)
        let days = heart.stops(.day, months: months)
        #expect(days.count == 200 && days[70].value == nil && days[10].value == 50)
        #expect(heart.stops(.month, months: months).contains { $0.value == nil })
    }

    @Test func activitiesCountByTheWeek() throws {
        // An hour every Saturday.
        let (time, months) = try Self.course(.activityTime, 210) { $0 % 7 == 2 ? 60 : 0 }
        #expect(abs((time.average(20_100...20_127)?.value ?? 0) - 60) < 0.001)
        #expect(time.average(20_002...20_003)?.value == 60, "two days are not stretched to a week")
        #expect(time.stops(.week, months: months).allSatisfy { $0.value == 60 })
        #expect(time.marks.allSatisfy { $0?.isReal != true })
    }

    @Test func theMadeUpYears() throws {
        let sample = try SampleTests.sample(.years)
        _ = try sample.pages.trendHistory(now: sample.now)
        var start = Date.now
        let history = try #require(try sample.pages.trendHistory(now: sample.now))
        print("history of \(history.days.count) days in \(Date.now.timeIntervalSince(start)) s")
        #expect(history.courses.map(\.measure) == TrendMeasure.allCases && !history.isShort)
        #expect(history.months.last?.days.upperBound == SampleTests.day)
        #expect(history.months.indices.contains { !history.changed[$0].isEmpty })
        print(history.changed.map(\.count))
        for day in [history.days.lowerBound, 20_100, SampleTests.day - 40, SampleTests.day] {
            #expect(abs(history.day(at: history.place(of: Double(day))) - Double(day)) < 0.001)
        }
        let lines = TrendLines(try #require(history.courses.first), in: history)
        #expect(lines.stops(.day, from: 20_600.5, to: 20_610.5).map(\.days.lowerBound) == Array(20_601...20_610))
        #expect(lines.stops(.day, from: 0, to: 1).isEmpty)
        start = .now
        for course in history.courses {
            for step in [TrendStep.day, .week, .month] {
                let stops = course.stops(step, months: history.months)
                #expect(stops.last?.usual != nil && stops.last?.value != nil, "\(course.measure) \(step)")
            }
            #expect(history.periods(of: course, from: history.months.count - 1, count: 1).map(\.kind) == [.shown, .before, .yearBefore])
        }
        print("lines in \(Date.now.timeIntervalSince(start)) s")
        let last = try #require(history.months.last?.days)
        start = .now
        for measure in [TrendMeasure.sleep, .activityDistance] {
            let course = try #require(history.courses.first { $0.measure == measure })
            let parts = try sample.pages.trendParts(course, days: last), whole = try #require(course.average(last)?.value)
            #expect(abs(parts.filter { $0.kind != .stage(.awake) }.reduce(0) { $0 + $1.value } - whole) < 0.01 && parts.count > 1)
        }
        print("parts in \(Date.now.timeIntervalSince(start)) s")
    }

    @Test func fourWeeksHaveNoUsualYet() throws {
        let sample = try SampleTests.sample(.normal)
        let history = try #require(try sample.pages.trendHistory(now: sample.now))
        #expect(history.isShort && history.courses.allSatisfy { $0.average(history.days) != nil })
        #expect(try TrendsTests.store([]).trendHistory(now: 20_000 * 1440) == nil)
    }

    @Test func words() {
        let us = Words(locale: Locale(identifier: "en_US")), metric = Words(locale: Locale(identifier: "de_DE"))
        #expect(us.difference(-27.4, of: .sleep) == "−27\u{A0}min" && us.difference(3.2, of: .restingHeart) == "+3")
        let mark = TrendMark(value: 52, change: -4.2, reach: 2)
        #expect(us.spoken(mark, of: .restingHeart) == "4 below usual" && mark.usual == 54.2...58.2)
        #expect(us.spoken(mark, of: .sleep) == "4 minutes below usual")
        #expect(us.figures(432, of: .sleep).map(\.number) == ["7", "12"])
        #expect(us.ticks(0...12_500, of: .steps, count: 4).map(\.text) == ["0", "5k", "10k"])
        #expect(us.ticks(400...500, of: .sleep, count: 4).map(\.text) == ["7 h", "7:30", "8 h"])
        #expect(us.ticks(0...3218.7, of: .activityDistance, count: 3).map(\.text) == ["0", "1", "2"])
        #expect(metric.ticks(0...900, of: .activityClimb, count: 3).map(\.text) == ["0", "500"])
    }
}
