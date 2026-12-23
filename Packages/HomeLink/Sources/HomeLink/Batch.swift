import Foundation
import WatchData
import WatchStore

/// The data part of one batch, built from the store's pending changes.
struct Batch {
    /// The JSON members after the message's own: `"series":[...],"daily":[...]`.
    var content: String
    /// The last change it covers.
    var through: Int

    /// The same content built again has the same id. The change number tells a value that went back to an earlier
    /// one from a repeat.
    var id: String { "b-" + Pairing.sha256(Data("\(content)#\(through)".utf8)).prefix(32) }

    /// Older hours may be gone from Home Assistant, which then only takes them inside `replace_range`: the
    /// shortest time it can be set to keep samples is 14 days.
    static let replacedAfter = 13 * 86400
    /// Home Assistant drops what is older than 400 days.
    static let oldest = 399 * 86400
    /// Nil when nothing is pending. `limit` is the size aimed for in bytes. What is not of `kinds` counts as sent.
    static func next(from store: WatchStore, now: Int, limit: Int, kinds: Set<DataKind>) throws -> Batch? {
        var most = 5000
        while true {
            let pending = try store.pending(.homeAssistant, limit: most)
            if pending.isEmpty { return nil }
            guard let batch = try build(pending, from: store, now: now, limit: limit, kinds: kinds) else { return nil }
            if batch.content.isEmpty {
                // Nothing in it that Home Assistant takes.
                try store.confirm(.homeAssistant, through: batch.through)
            } else if batch.content.utf8.count > limit, most > 1 {
                most = max(1, min(most, pending.count) / 2)
            } else {
                return batch
            }
        }
    }

    private static func build(_ pending: [Change], from store: WatchStore, now: Int, limit: Int,
                              kinds: Set<DataKind>) throws -> Batch? {
        let cursor = try store.confirmed(.homeAssistant)
        var series: [Metric: [Int: [Point]]] = [:]
        var daily: [Daily] = [], sleep: [SleepEntry] = [], activities: [ActivityEntry] = []
        var replaced: ClosedRange<Int>?
        var through: Int?
        var size = 0

        for change in pending {
            switch change.item {
            case .samples(let metric, let hour):
                guard kinds.contains(DataKind(metric)), hour >= (now - oldest) / 3600 else { break }
                guard let chunk = try store.chunks(metric, hours: hour...hour).first else { break }
                if hour < (now - replacedAfter) / 3600 || chunk.removedAt > cursor {
                    if let range = replaced {
                        // `replace_range` removes all of the named metrics it covers, so it never spans an hour that
                        // is not in this batch: Home Assistant may know more about it than a new phone does.
                        guard hour >= range.lowerBound - 1, hour <= range.upperBound + 1 else { return try finish() }
                        replaced = min(range.lowerBound, hour)...max(range.upperBound, hour)
                    } else {
                        replaced = hour...hour
                    }
                }
                series[metric, default: [:]][hour] = chunk.points
                size += chunk.points.count * 18 + 20
                if metric.isDayTotal, let zone = try store.chunks(.utcOffset, hours: hour...hour).first {
                    series[.utcOffset, default: [:]][hour] = zone.points
                }
            case .day(let day):
                if let record = try store.day(day).flatMap({ Daily($0, kinds: kinds) }) {
                    daily.append(record)
                    size += 250
                }
            case .night(let id):
                if kinds.contains(.sleep), let night = try store.night(id: id) {
                    sleep.append(SleepEntry(night))
                    size += 300 + night.stages.count * 32
                }
            case .activity(let id):
                if kinds.contains(.activities), let activity = try store.activity(id: id) {
                    activities.append(ActivityEntry(activity))
                    size += 300
                }
            }
            through = change.number
            if size >= limit || daily.count == 1000 || sleep.count == 1000 || activities.count == 1000 { break }
        }
        return try finish()

        func finish() throws -> Batch? {
            guard let through else { return nil }
            // Inside the range Home Assistant deletes all of each named metric, so all of it goes along.
            if let replaced {
                for metric in series.keys {
                    for chunk in try store.chunks(metric, hours: replaced) {
                        series[metric]?[chunk.hour] = chunk.points
                    }
                }
            }
            var members: [String] = []
            if !series.isEmpty { members.append("\"series\":[" + Self.json(series) + "]") }
            if !daily.isEmpty { members.append("\"daily\":" + (try Self.encode(daily))) }
            if !sleep.isEmpty { members.append("\"sleep\":" + (try Self.encode(sleep))) }
            if !activities.isEmpty { members.append("\"activities\":" + (try Self.encode(activities))) }
            if let replaced {
                members.append("""
                    "replace_range":{"from":\(replaced.lowerBound * 3600),"to":\((replaced.upperBound + 1) * 3600)}
                    """)
            }
            return Batch(content: members.joined(separator: ","), through: through)
        }
    }

    /// Written by hand: it is most of every batch.
    private static func json(_ series: [Metric: [Int: [Point]]]) -> String {
        series.sorted { $0.key.rawValue < $1.key.rawValue }.map { metric, hours in
            var text = "{\"m\":\"\(metric.name)\",\"s\":["
            var isFirst = true
            for (_, points) in hours.sorted(by: { $0.key < $1.key }) {
                for point in points {
                    if !isFirst { text += "," }
                    isFirst = false
                    text += "[\(point.time),"
                    if let whole = Int(exactly: point.value) { text += "\(whole)]" } else { text += "\(point.value)]" }
                }
            }
            return text + "]}"
        }.joined(separator: ",")
    }

    static func encode(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}

private struct Daily: Encodable {
    struct HRV: Encodable {
        var last_night_avg, weekly_avg, baseline_low, baseline_high: Int?
        var status: String?
    }

    var date: String
    var as_of: Int
    var resting_hr, step_goal, total_kcal: Int?
    var hrv: HRV?

    /// Nil when the day has nothing but running totals, which travel as series.
    init?(_ day: DayRecord, kinds: Set<DataKind>) {
        let parts = day.day.components
        let numbers = (parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        date = String(format: "%04d-%02d-%02d", numbers.0, numbers.1, numbers.2)
        (as_of, resting_hr, step_goal, total_kcal) = (day.asOf, day.restingHeartRate, day.stepGoal, day.totalCalories)
        hrv = day.hrv.map {
            let status: String? = switch $0.status {
            case .poor: "poor"
            case .low: "low"
            case .unbalanced: "unbalanced"
            case .balanced: "balanced"
            case HRVStatus.none?, nil: nil
            }
            return HRV(last_night_avg: $0.lastNight, weekly_avg: $0.weeklyAverage, baseline_low: $0.baselineLow,
                       baseline_high: $0.baselineHigh, status: status)
        }
        if !kinds.contains(.heart) { (resting_hr, hrv) = (nil, nil) }
        if !kinds.contains(.steps) { (step_goal, total_kcal) = (nil, nil) }
        if resting_hr == nil, step_goal == nil, total_kcal == nil, hrv == nil { return nil }
    }
}

private struct SleepEntry: Encodable {
    enum Part: Encodable {
        case time(Int)
        case stage(String)

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .time(let value): try container.encode(value)
            case .stage(let value): try container.encode(value)
            }
        }
    }

    struct Charge: Encodable { var start, end: Int? }

    var id: String
    var final = true
    var is_nap: Bool
    var start, end, tz_offset_min, as_of, duration_min: Int
    var score, min_hr, hrv_avg, awakenings: Int?
    var avg_hr, avg_stress, avg_resp, avg_spo2: Double?
    var stages_min: [String: Int]?
    var timeline: [[Part]]?
    var body_battery: Charge?

    init(_ night: Night) {
        (id, is_nap, start, end, as_of) = (night.id, night.isNap, night.start, night.end, night.updated)
        (tz_offset_min, duration_min, score) = (night.utcOffset / 60, night.asleepMinutes, night.score)
        (avg_hr, min_hr, avg_stress) = (night.averageHeartRate, night.minimumHeartRate, night.averageStress)
        (avg_resp, avg_spo2, hrv_avg) = (night.averageRespiration, night.averageSpO2, night.hrv)
        awakenings = night.awakenings
        if night.bodyBatteryStart != nil || night.bodyBatteryEnd != nil {
            body_battery = Charge(start: night.bodyBatteryStart, end: night.bodyBatteryEnd)
        }
        let names: [(SleepLevel, String)] = [(.deep, "deep"), (.light, "light"), (.rem, "rem"), (.awake, "awake")]
        if !night.stages.isEmpty {
            stages_min = Dictionary(uniqueKeysWithValues: names.map { ($0.1, night.minutes(of: $0.0)) })
            timeline = night.stages.prefix(1000).compactMap { stage in
                names.first { $0.0 == stage.sleepLevel }.map {
                    [.time(stage.start), .time(stage.end), .stage($0.1)]
                }
            }
        }
    }
}

private struct ActivityEntry: Encodable {
    var id, sport: String
    var name: String?
    var start, duration_s: Int
    var distance_m: Double?
    var calories, avg_hr, max_hr, ascent_m: Int?

    init(_ activity: ActivitySummary) {
        (id, sport, name, start) = (activity.id, activity.sport, activity.name, activity.start)
        (duration_s, distance_m, calories) = (activity.duration, activity.distance, activity.calories)
        (avg_hr, max_hr) = (activity.averageHeartRate, activity.maximumHeartRate)
        ascent_m = activity.ascent
    }
}
