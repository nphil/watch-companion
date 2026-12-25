import Foundation
import WatchData
import WatchStore

/// Something a person is proud of, and when it was.
public struct PersonalRecord: Equatable, Sendable, Identifiable {
    public enum Value: Equatable, Sendable {
        /// Metres.
        case distance(Double)
        case height(Double)
        /// Minutes.
        case time(Double)
        /// Seconds over a distance.
        case race(Double)
        case steps(Int)
        case days(Int)
        case score(Int)
        case heart(Int)
    }

    public var id: String
    public var label: String
    public var value: Value
    /// Days since 1970 on the watch's clock.
    public var day: Int
    /// Nil for what belongs to a day, not to an activity.
    public var activity: ActivityRow?

    /// Set within the last 30 days.
    public func isNew(today: Int) -> Bool { today - day < 30 }
}

public struct RecordGroup: Equatable, Sendable, Identifiable {
    public var id: String
    public var records: [PersonalRecord]
}

public enum Records {
    /// By sport group, then what whole days hold. `rows` are newest first; a record kept equal stays the first one's.
    static func groups(rows: [ActivityRow], efforts: [BestEffort], days: [DayRecord], nights: [Night]) -> [RecordGroup] {
        var bests: [String: [BestEffort.Kind: Double]] = [:]
        for effort in efforts { bests[effort.activity, default: [:]][effort.kind] = effort.value }
        let byDoing = Dictionary(grouping: rows.reversed(), by: \.doing)
        var groups: [RecordGroup] = []
        for doing in [Doing.hiking, .running, .cycling, .walking, .swimming, .strength, .other] {
            guard let rows = byDoing[doing] else { continue }
            var records: [PersonalRecord] = []
            /// The first activity with the best of `of`; `isLess` when less is better.
            func add(_ label: String, isLess: Bool = false, _ of: (ActivityRow) -> Double?, _ value: (Double) -> PersonalRecord.Value) {
                var best: (row: ActivityRow, amount: Double)?
                for row in rows {
                    guard let amount = of(row), amount > 0 else { continue }
                    if let best, isLess ? amount >= best.amount : amount <= best.amount { continue }
                    best = (row, amount)
                }
                guard let best else { return }
                records.append(PersonalRecord(id: "\(doing.rawValue) \(label)", label: label, value: value(best.amount),
                                              day: best.row.day, activity: best.row))
            }
            add(doing == .cycling ? "Farthest" : "Longest distance", { $0.distance }, { .distance($0) })
            add("Longest time", { $0.length }, { .time($0) })
            add("Most climb", { $0.climb.map(Double.init) }, { .height($0) })
            add("Highest point", { bests[$0.id]?[.highest] }, { .height($0) })
            if doing == .running {
                for (kind, label) in [(BestEffort.Kind.mile, "1 mile"), (.fiveK, "5 km"), (.tenK, "10 km"),
                                      (.halfMarathon, "Half marathon"), (.marathon, "Marathon")] {
                    add(label, isLess: true, { bests[$0.id]?[kind] }, { .race($0) })
                }
            }
            if !records.isEmpty { groups.append(RecordGroup(id: doing.kind, records: records)) }
        }
        let daily = dayRecords(days: days, nights: nights)
        if !daily.isEmpty { groups.append(RecordGroup(id: "Days", records: daily)) }
        return groups
    }

    /// `days` and `nights` oldest first.
    private static func dayRecords(days: [DayRecord], nights: [Night]) -> [PersonalRecord] {
        var steps: (value: Int, day: Int)?, heart: (value: Int, day: Int)?, score: (value: Int, day: Int)?
        var streak = (count: 0, day: 0), longest = (count: 0, day: 0)
        for record in days {
            let day = record.day.daysSince1970
            if let value = record.steps, value > steps?.value ?? 0 { steps = (value, day) }
            if let value = record.restingHeartRate, value > 0, value < heart?.value ?? .max { heart = (value, day) }
            // A day short of its goal, or without one, and a day that is missing end the streak.
            guard let walked = record.steps, let goal = record.stepGoal, goal > 0, walked >= goal else {
                streak.count = 0
                continue
            }
            streak = (day == streak.day + 1 ? streak.count + 1 : 1, day)
            if streak.count > longest.count { longest = streak }
        }
        for night in nights where !night.isNap {
            if let value = night.score, value > score?.value ?? 0 { score = (value, night.day.daysSince1970) }
        }
        var records: [PersonalRecord] = []
        func add(_ label: String, _ value: PersonalRecord.Value, _ day: Int) {
            records.append(PersonalRecord(id: label, label: label, value: value, day: day))
        }
        if let steps { add("Most steps", .steps(steps.value), steps.day) }
        if longest.count > 1 { add("Step goal streak", .days(longest.count), longest.day) }
        if let score { add("Best sleep score", .score(score.value), score.day) }
        if let heart { add("Lowest resting heart rate", .heart(heart.value), heart.day) }
        return records
    }
}

extension Words {
    /// "7:12", "1:42:05".
    public func race(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return s < 3600 ? "\(s / 60):\(two(s % 60))" : "\(s / 3600):\(two(s / 60 % 60)):\(two(s % 60))"
    }

    /// "Dec 6", "Dec 6, 2024" for another year.
    public func recordDate(_ day: Int, today: Int) -> String {
        let year = ActivityLog.month(of: day).year
        return year == ActivityLog.month(of: today).year ? date(day) : "\(date(day)), \(year)"
    }

    public func value(_ value: PersonalRecord.Value) -> String {
        switch value {
        case .distance(let metres): distance(metres)
        case .height(let metres): height(metres)
        case .time(let minutes): length(minutes)
        case .race(let seconds): race(seconds)
        case .steps(let count): number(Double(count))
        case .days(let count): "\(count) days"
        case .score(let score): "\(score)"
        case .heart(let rate): "\(rate) bpm"
        }
    }
}

extension Pages {
    /// Reads no recording: what they hold is kept beside the activities.
    public func records() throws -> [RecordGroup] {
        let rows = try allRows()
        let held = try store.holdings()
        var days: [DayRecord] = [], nights: [Night] = []
        if let first = held.first {
            let last = LocalDay(daysSince1970: first.daysSince1970 + 100_000)
            days = try store.days(from: first, through: last)
            nights = try store.nights(from: first, through: last)
        }
        return Records.groups(rows: rows, efforts: try store.bestEfforts(), days: days, nights: nights)
    }
}
