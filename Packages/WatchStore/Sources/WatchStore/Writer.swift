import Foundation
import GRDB
import WatchData

/// How an hour of samples is packed: per sample the second within the hour and the value, little endian.
enum Blob {
    static func points(_ data: Data, hour: Int) -> [Point] {
        data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 6).map { at in
                let second = UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                let bits = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: at + 2, as: UInt32.self))
                // Three decimals: what a Float holds of the watch's values without its own noise.
                let value = (Double(Float(bitPattern: bits)) * 1000).rounded() / 1000
                return Point(time: hour * 3600 + Int(second), value: value)
            }
        }
    }

    static func data(_ values: [(second: Int, value: Float)]) -> Data {
        var data = Data(capacity: values.count * 6)
        for (second, value) in values {
            withUnsafeBytes(of: UInt16(second).littleEndian) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}

/// The keys of the `fact` table: day values that come one at a time, the newest wins.
enum Fact: Int {
    case restingHeartRate = 1, stepGoal, restingEnergy, hrvLastNight, hrvWeek, hrvLow, hrvHigh, hrvStatus
}

/// Writes what reports say, within one transaction. Each row it really changes gets the next change number.
struct Writer {
    let db: Database
    let now: Int
    /// The newest change number.
    var number: Int
    private let first: Int

    init(_ db: Database, now: Int) throws {
        self.db = db
        self.now = now
        number = try Int.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'seq'") ?? 0
        first = number
    }

    mutating func next() -> Int {
        number += 1
        return number
    }

    func finish() throws {
        guard number != first else { return }
        try db.execute(sql: "INSERT OR REPLACE INTO meta VALUES ('seq', ?)", arguments: [number])
    }

    mutating func apply(_ report: WatchReport, file: String) throws {
        var samples: [Metric: [Int: Double]] = [:]
        func add(_ metric: Metric, _ time: Date, _ value: Double) {
            samples[metric, default: [:]][Int(time.timeIntervalSince1970)] = value
        }
        let offset = report.utcOffset
        var days: Set<Int> = []
        if let monitoring = report.monitoring {
            for sample in monitoring.heartRate { add(.heartRate, sample.time, Double(sample.value)) }
            for sample in monitoring.stress { add(.stress, sample.time, Double(sample.value)) }
            for sample in monitoring.bodyBattery { add(.bodyBattery, sample.time, Double(sample.value)) }
            for sample in monitoring.breathing { add(.respiration, sample.time, sample.value) }
            for sample in monitoring.bloodOxygen { add(.spo2, sample.time, Double(sample.value.percent)) }
            try addTotals(monitoring, offset: offset, days: &days)
        }
        for reading in report.solar { add(.solar, reading.time, Double(reading.level)) }
        for reading in report.battery { add(.battery, reading.time, reading.level) }
        if let summary = report.heartRateVariability?.summary {
            let day = LocalDay(summary.time, utcOffset: offset).daysSince1970
            let time = Int(summary.time.timeIntervalSince1970)
            try fact(.hrvLastNight, day, time, summary.lastNightAverage)
            try fact(.hrvWeek, day, time, summary.weeklyAverage)
            try fact(.hrvLow, day, time, summary.baselineBalancedLower)
            try fact(.hrvHigh, day, time, summary.baselineBalancedUpper)
            try fact(.hrvStatus, day, time, summary.status.map { Double($0.rawValue) })
            days.insert(day)
        }
        var totals: [Int: DayTotals] = [:]
        for day in days {
            let computed = try dayTotals(day)
            for (metric, values) in computed.series { samples[metric, default: [:]].merge(values) { _, new in new } }
            totals[day] = computed
        }

        let summary = report.activity.flatMap(Self.summary)
        let workoutHours = try setWorkoutMinutes(report.activity?.track, of: summary?.id, file: file)

        // Numbered hour by hour, so that what is sent in the order of change numbers is sent in the order of time.
        var hours: [Int: [Metric: [Int: Double]]] = [:]
        for (metric, values) in samples {
            for (time, value) in values { hours[time / 3600, default: [:]][metric, default: [:]][time % 3600] = value }
        }
        for hour in workoutHours where hours[hour]?[.heartRate] == nil {
            hours[hour, default: [:]][.heartRate] = [:]
        }
        for (hour, metrics) in hours.sorted(by: { $0.key < $1.key }) {
            for (metric, values) in metrics.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                try write(metric, hour: hour, values)
            }
        }
        for (day, computed) in totals.sorted(by: { $0.key < $1.key }) { try refreshDay(day, computed) }

        if let sleep = report.sleep { try addSleep(sleep, offset: offset) }
        if let metrics = report.metrics { try addTraining(metrics, offset: offset) }
        if let needs = report.metrics?.sleepNeed { try addSleepNeed(needs) }
        // New samples and HRV values may change what is known about nights that came earlier.
        let times = samples.values.flatMap(\.keys) + workoutHours.flatMap { [$0 * 3600, $0 * 3600 + 3599] }
        if let low = times.min(), let high = times.max() { try refreshNights(from: low, to: high) }
        for day in days where report.heartRateVariability != nil {
            let start = day * 86400 - offset
            try refreshNights(from: start - 86400, to: start + 86400)
        }
        if let summary, try addActivity(summary, file: file) {
            try keepWay(report.activity?.track, of: summary)
            try keepEfforts(report.activity?.track, of: summary)
        }
    }

    // MARK: Samples

    private mutating func write(_ metric: Metric, hour: Int, _ values: [Int: Double]) throws {
        let row = try Data.fetchOne(db, sql: "SELECT data FROM chunk WHERE metric = ? AND hour = ?",
                                    arguments: [metric.rawValue, hour])
        var merged: [Int: Float] = [:]
        for point in Blob.points(row ?? Data(), hour: 0) { merged[point.time] = Float(point.value) }
        let old = merged
        let minutes = metric == .heartRate ? try workoutMinutes(hour: hour) : []
        // What recordings put there is taken out and put back, so that all-day data that came since wins.
        for minute in minutes where minute.isShown { merged[minute.second] = nil }
        for (second, value) in values { merged[second] = Float(value) }
        if !minutes.isEmpty { try fill(&merged, with: minutes, hour: hour) }
        // Compared as read, so that rounding never counts as a change.
        func rounded(_ value: Float) -> Double { (Double(value) * 1000).rounded() }
        guard merged.count != old.count || merged.contains(where: { old[$0.key].map(rounded) != rounded($0.value) })
        else { return }
        let ordered = merged.sorted { $0.key < $1.key }
        let numbers = ordered.map { Double($0.value) }
        let number = next()
        let removed = old.keys.contains { merged[$0] == nil } ? number : 0
        try db.execute(sql: """
            INSERT INTO chunk VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (metric, hour) DO UPDATE SET
            seq = excluded.seq, removed = max(removed, excluded.removed), n = excluded.n, lo = excluded.lo,
            hi = excluded.hi, total = excluded.total, data = excluded.data
            """, arguments: [metric.rawValue, hour, number, removed, ordered.count, numbers.min(), numbers.max(),
                             numbers.reduce(0, +), Blob.data(ordered.map { ($0.key, $0.value) })])
    }

    // MARK: Workout minutes

    /// A minute of a recording. `value` is nil once its activity is gone; `isShown` says that the heart rate
    /// series holds it now.
    private struct WorkoutMinute {
        var second: Int
        var value: Float?
        var isShown: Bool
    }

    /// Keeps the recording's heart rate, one value a minute, and drops that of activities this file no longer
    /// holds. Returns the hours of the heart rate series to write again.
    private mutating func setWorkoutMinutes(_ track: Track?, of id: String?, file: String) throws -> Set<Int> {
        var changed: [String] = []
        for gone in try String.fetchAll(db, sql: "SELECT id FROM activity WHERE file = ? AND id IS NOT ?",
                                        arguments: [file, id]) {
            try removeActivity(gone)
            changed.append(gone)
        }
        if let id { changed.append(id) }
        for activity in changed {
            try db.execute(sql: "UPDATE workout_minute SET value = NULL WHERE activity = ?", arguments: [activity])
        }
        if let id, let track {
            var minutes: [Int: (sum: Int, count: Int)] = [:]
            for i in 0..<track.count {
                guard let rate = track.heartRate(at: i), rate > 0 else { continue }
                let minute = Int(track.time(at: i).timeIntervalSince1970) / 60 * 60
                let old = minutes[minute] ?? (0, 0)
                minutes[minute] = (old.sum + rate, old.count + 1)
            }
            let statement = try db.cachedStatement(sql: """
                INSERT INTO workout_minute VALUES (?, ?, ?, 0) ON CONFLICT (t) DO UPDATE SET
                activity = excluded.activity, value = excluded.value
                """)
            for (minute, rates) in minutes {
                try statement.execute(arguments: [minute, id, (Double(rates.sum) / Double(rates.count)).rounded()])
            }
        }
        var hours: Set<Int> = []
        for activity in changed {
            hours.formUnion(try Int.fetchAll(db, sql: "SELECT t / 3600 FROM workout_minute WHERE activity = ?",
                                             arguments: [activity]))
        }
        return hours
    }

    private func workoutMinutes(hour: Int) throws -> [WorkoutMinute] {
        try Row.fetchAll(db.cachedStatement(sql: """
            SELECT t, value, shown FROM workout_minute WHERE t >= ? AND t < ?
            """), arguments: [hour * 3600, (hour + 1) * 3600]).map {
            WorkoutMinute(second: $0[0] - hour * 3600, value: $0[1], isShown: $0[2])
        }
    }

    /// Puts each recorded minute into the hour, unless the all-day data already has that minute.
    private func fill(_ samples: inout [Int: Float], with minutes: [WorkoutMinute], hour: Int) throws {
        let covered = Set(samples.keys.map { $0 / 60 })
        for minute in minutes {
            let time = hour * 3600 + minute.second
            guard let value = minute.value else {
                try db.execute(sql: "DELETE FROM workout_minute WHERE t = ?", arguments: [time])
                continue
            }
            let isShown = !covered.contains(minute.second / 60)
            if isShown { samples[minute.second] = value }
            if isShown != minute.isShown {
                try db.execute(sql: "UPDATE workout_minute SET shown = ? WHERE t = ?", arguments: [isShown, time])
            }
        }
    }

    // MARK: Training values

    private func addTraining(_ metrics: TrainingMetrics, offset: Int) throws {
        func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }
        func recovery(_ time: Date, _ minutes: Int) throws {
            try db.execute(sql: "INSERT OR REPLACE INTO recovery VALUES (?, ?)", arguments: [seconds(time), minutes])
        }
        /// One value a day and source; the watch's own weekly load, which has the band, goes before an acute load.
        func load(_ time: Date, _ value: Int?, isWeekly: Bool, low: Int? = nil, high: Int? = nil) throws {
            guard let value, value >= 0 else { return }
            let hasBand = low.map { low in high.map { low >= 0 && $0 > 0 && $0 >= low } ?? false } ?? false
            try db.execute(sql: """
                INSERT INTO training_load VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (day, weekly) DO UPDATE SET
                t = excluded.t, load = excluded.load, low = excluded.low, high = excluded.high
                WHERE excluded.t >= training_load.t
                """, arguments: [LocalDay(time, utcOffset: offset).daysSince1970, isWeekly, seconds(time), value,
                                 hasBand ? low : nil, hasBand ? high : nil])
        }
        try addReadiness(metrics, offset: offset)
        for value in metrics.recovery { try recovery(value.start, value.minutes) }
        for value in metrics.readiness {
            if let minutes = value.recoveryTime { try recovery(value.time, minutes) }
            try load(value.time, value.acuteLoad, isWeekly: false)
        }
        for value in metrics.load { try load(value.time, value.acute, isWeekly: false) }
        for value in metrics.status {
            try load(value.time, value.weeklyLoad, isWeekly: true, low: value.targetLoadMinimum,
                     high: value.targetLoadMaximum)
        }
        for value in metrics.vo2Max where value.value > 0 {
            try db.execute(sql: """
                INSERT INTO vo2_max VALUES (?, ?, ?, ?) ON CONFLICT (cycling, day) DO UPDATE SET
                t = excluded.t, value = excluded.value WHERE excluded.t >= vo2_max.t
                """, arguments: [value.sport == Sport.cycling.rawValue,
                                 LocalDay(value.time, utcOffset: offset).daysSince1970, seconds(value.time),
                                 (value.value * 10).rounded() / 10])
        }
    }

    private func points(_ metric: Metric, from: Int, to: Int) throws -> [Point] {
        try WatchStore.points(db, metric, from: from, to: to)
    }

    // MARK: Day totals

    /// The watch's running totals are kept per kind of movement and merged by the larger value, so that files
    /// which repeat each other count once. The day's series are computed from all of them.
    private func addTotals(_ monitoring: Monitoring, offset: Int, days: inout Set<Int>) throws {
        /// A total stamped midnight closes the day before; it must stay inside that day.
        func time(_ date: Date, _ day: LocalDay) -> Int {
            let start = day.daysSince1970 * 86400 - offset
            return min(max(Int(date.timeIntervalSince1970), start), start + 86399)
        }
        let statement = try db.cachedStatement(sql: """
            INSERT INTO total VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (day, t, type) DO UPDATE SET
            utc_offset = excluded.utc_offset,
            steps = max(coalesce(steps, excluded.steps), coalesce(excluded.steps, steps)),
            distance = max(coalesce(distance, excluded.distance), coalesce(excluded.distance, distance)),
            kcal = max(coalesce(kcal, excluded.kcal), coalesce(excluded.kcal, kcal)),
            moderate = max(coalesce(moderate, excluded.moderate), coalesce(excluded.moderate, moderate)),
            vigorous = max(coalesce(vigorous, excluded.vigorous), coalesce(excluded.vigorous, vigorous)),
            ascent = max(coalesce(ascent, excluded.ascent), coalesce(excluded.ascent, ascent))
            """)
        var newest: [Int: Int] = [:]
        func add(_ date: Date, _ day: LocalDay, type: Int, steps: Int? = nil, distance: Double? = nil,
                 kcal: Int? = nil, moderate: Int? = nil, vigorous: Int? = nil, ascent: Double? = nil) throws {
            let t = time(date, day)
            try statement.execute(arguments: [day.daysSince1970, t, type, offset, steps, distance, kcal, moderate,
                                              vigorous, ascent])
            days.insert(day.daysSince1970)
            newest[day.daysSince1970] = max(newest[day.daysSince1970] ?? t, t)
        }
        for total in monitoring.totals {
            try add(total.time, total.day, type: total.activity.rawValue,
                    steps: total.activity.countsSteps ? total.steps : nil, distance: total.distance,
                    kcal: total.activeCalories)
        }
        for total in monitoring.intensityTotals {
            try add(total.time, total.day, type: -1, moderate: total.moderate, vigorous: total.vigorous)
        }
        for total in monitoring.climbTotals {
            try add(total.time, total.day, type: -1, ascent: total.ascent)
        }
        for (day, t) in newest {
            try fact(.stepGoal, day, t, monitoring.stepGoal.map(Double.init))
            try fact(.restingEnergy, day, t, monitoring.restingEnergyPerDay.map(Double.init))
        }
        for reading in monitoring.restingHeartRate {
            let day = LocalDay(reading.time, utcOffset: offset).daysSince1970
            try fact(.restingHeartRate, day, Int(reading.time.timeIntervalSince1970),
                     (reading.today ?? reading.average).map(Double.init))
            days.insert(day)
        }
    }

    private func fact(_ key: Fact, _ day: Int, _ t: Int, _ value: Double?) throws {
        guard let value, value > 0 else { return }
        try db.execute(sql: """
            INSERT INTO fact VALUES (?, ?, ?, ?) ON CONFLICT (day, key) DO UPDATE SET t = excluded.t,
            value = excluded.value WHERE excluded.t >= fact.t
            """, arguments: [day, key.rawValue, t, value])
    }

    private struct DayTotals {
        var series: [Metric: [Int: Double]] = [:]
        var steps: Int?, distance: Double?, calories: Int?, intensity: Int?, floors: Int?
        var offset: Int?, newest: Int?
    }

    private func dayTotals(_ day: Int) throws -> DayTotals {
        var result = DayTotals()
        var steps: [Int: Int] = [:], distance: [Int: Double] = [:], calories: [Int: Int] = [:]
        var moderate: Int?, vigorous: Int?
        var zone: (hour: Int, offset: Int)?
        let rows = try Row.fetchCursor(db, sql: """
            SELECT t, type, utc_offset, steps, distance, kcal, moderate, vigorous, ascent FROM total WHERE day = ?
            ORDER BY t, type
            """, arguments: [day])
        while let row = try rows.next() {
            let t: Int = row[0], type: Int = row[1], offset: Int = row[2]
            if let value: Int = row[3] { steps[type] = value }
            if let value: Double = row[4] { distance[type] = value }
            if let value: Int = row[5] { calories[type] = value }
            if let value: Int = row[6] { moderate = value }
            if let value: Int = row[7] { vigorous = value }
            // Vigorous minutes count twice.
            if moderate != nil || vigorous != nil { result.intensity = (moderate ?? 0) + 2 * (vigorous ?? 0) }
            // A floor is 3.048 metres.
            if let value: Double = row[8] { result.floors = Int(value / 3.048) }
            if !steps.isEmpty { result.steps = steps.values.reduce(0, +) }
            if !distance.isEmpty { result.distance = distance.values.reduce(0, +) }
            if !calories.isEmpty { result.calories = calories.values.reduce(0, +) }
            let values: [(Metric, Double?)] = [
                (.steps, result.steps.map(Double.init)), (.distance, result.distance),
                (.activeCalories, result.calories.map(Double.init)),
                (.intensityMinutes, result.intensity.map(Double.init)), (.floors, result.floors.map(Double.init)),
            ]
            for case let (metric, value?) in values { result.series[metric, default: [:]][t] = value }
            // The offset goes with the totals: once an hour and whenever it changes.
            if zone?.hour != t / 3600 || zone?.offset != offset {
                result.series[.utcOffset, default: [:]][t] = Double(offset / 60)
                zone = (t / 3600, offset)
            }
            result.offset = offset
            result.newest = t
        }
        return result
    }

    private mutating func refreshDay(_ day: Int, _ totals: DayTotals) throws {
        var facts: [Fact: (t: Int, value: Double)] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT key, t, value FROM fact WHERE day = ?", arguments: [day]) {
            if let key = Fact(rawValue: row[0]) { facts[key] = (row[1], row[2]) }
        }
        let offset: Int
        if let known = totals.offset {
            offset = known
        } else {
            offset = try Int.fetchOne(db, sql: "SELECT utc_offset FROM day WHERE day = ?", arguments: [day])
                ?? Int.fetchOne(db, sql: "SELECT utc_offset FROM file ORDER BY imported DESC LIMIT 1") ?? 0
        }
        let start = day * 86400 - offset
        guard let asOf = ([totals.newest].compactMap { $0 } + facts.values.map(\.t)).max() else { return }
        func whole(_ key: Fact) -> Int? { facts[key].map { Int($0.value.rounded()) } }
        let passed = Double(min(max(asOf - start + 1, 0), 86400)) / 86400
        let total = facts[.restingEnergy].map { Int(($0.value * passed).rounded()) + (totals.calories ?? 0) }
        let values: [(any DatabaseValueConvertible)?] = [
            offset, asOf, totals.steps, totals.distance, totals.calories, total, totals.floors, totals.intensity,
            whole(.restingHeartRate), whole(.stepGoal), whole(.hrvLastNight), whole(.hrvWeek), whole(.hrvLow),
            whole(.hrvHigh), whole(.hrvStatus),
        ]
        let new = values.map { $0?.databaseValue ?? .null }
        let old = try Row.fetchOne(db, sql: """
            SELECT utc_offset, asOf, steps, distance, activeCalories, totalCalories, floors, intensityMinutes,
            restingHeartRate, stepGoal, hrvLastNight, hrvWeek, hrvLow, hrvHigh, hrvStatus FROM day WHERE day = ?
            """, arguments: [day]).map { Array($0.databaseValues) }
        guard old != new else { return }
        try db.execute(sql: "INSERT OR REPLACE INTO day VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                       arguments: StatementArguments([day.databaseValue] + new + [next().databaseValue]))
    }

    // MARK: Nights

    private mutating func addSleep(_ sleep: Sleep, offset: Int) throws {
        func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }
        if let start = sleep.start.map(seconds), let end = sleep.end.map(seconds), end > start, end - start <= 86400 {
            var night = Night(id: "night-\(start)", isNap: false, start: start, end: end, utcOffset: offset)
            night.score = sleep.score?.overall
            night.parts = sleep.score
            night.stages = sleep.stages.filter { $0.level != .unmeasurable }.map {
                Night.Stage(start: seconds($0.start), end: seconds($0.end), level: $0.level.rawValue)
            }
            night.awakenings = sleep.awakenings
            night.restlessMoments = sleep.restlessMoments
            night.averageStress = sleep.averageStress
            night.skinTemperatureDeviation = sleep.skinTemperature?.deviation
            try addNight(night, deleted: false)
        }
        for nap in sleep.naps where nap.end > nap.start && seconds(nap.end) - seconds(nap.start) <= 86400 {
            try addNight(Night(id: "nap-\(seconds(nap.start))", isNap: true, start: seconds(nap.start),
                          end: seconds(nap.end), utcOffset: offset), deleted: nap.isDeleted)
        }
    }

    /// A night that overlaps a stored one is the same night, seen again.
    private mutating func addNight(_ night: Night, deleted: Bool) throws {
        var night = night
        var old: Night?
        if let data = try Data.fetchOne(db, sql: """
            SELECT record FROM night WHERE nap = ? AND start < ? AND start >= ? - 86400 AND "end" > ? ORDER BY start LIMIT 1
            """, arguments: [night.isNap, night.end, night.start, night.start]) {
            let stored = try JSONDecoder().decode(Night.self, from: data)
            old = stored
            night.id = stored.id
            night.score = night.score ?? stored.score
            night.parts = night.parts ?? stored.parts
            if night.stages.isEmpty { night.stages = stored.stages }
            night.awakenings = night.awakenings ?? stored.awakenings
            night.restlessMoments = night.restlessMoments ?? stored.restlessMoments
            night.averageStress = night.averageStress ?? stored.averageStress
            night.skinTemperatureDeviation = night.skinTemperatureDeviation ?? stored.skinTemperatureDeviation
        }
        try save(try complete(night), replacing: old, deleted: deleted)
    }

    mutating func refreshNights(from: Int, to: Int) throws {
        // No night is longer than a day, which spares looking at all the older ones.
        let rows = try Row.fetchAll(db, sql: """
            SELECT record, deleted FROM night WHERE start <= ? AND start >= ? - 86400 AND "end" >= ?
            """, arguments: [to, from, from])
        for row in rows {
            let night = try JSONDecoder().decode(Night.self, from: row["record"] as Data)
            try save(try complete(night), replacing: night, deleted: row["deleted"])
        }
    }

    /// Fills in what the all-day data and the HRV file say about the night.
    private func complete(_ night: Night) throws -> Night {
        var night = night
        func values(_ metric: Metric) throws -> [Double] {
            try points(metric, from: night.start, to: night.end + 1).map(\.value)
        }
        func average(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : (values.reduce(0, +) / Double(values.count) * 10).rounded() / 10
        }
        let heart = try values(.heartRate)
        night.averageHeartRate = average(heart)
        night.minimumHeartRate = heart.min().map { Int($0) }
        night.averageRespiration = try average(values(.respiration))
        night.averageSpO2 = try average(values(.spo2))
        if night.averageStress == nil { night.averageStress = try average(values(.stress)) }
        let charge = try values(.bodyBattery)
        night.bodyBatteryStart = charge.first.map { Int($0) }
        night.bodyBatteryEnd = charge.last.map { Int($0) }
        if !night.isNap {
            night.hrv = try Double.fetchOne(db, sql: "SELECT value FROM fact WHERE day = ? AND key = ?",
                                            arguments: [night.day.daysSince1970, Fact.hrvLastNight.rawValue])
                .map { Int($0.rounded()) }
        }
        return night
    }

    private mutating func save(_ night: Night, replacing old: Night?, deleted: Bool) throws {
        if let old, old == night,
           try Bool.fetchOne(db, sql: "SELECT deleted FROM night WHERE id = ?", arguments: [night.id]) == deleted {
            return
        }
        var night = night
        night.updated = now
        try db.execute(sql: "INSERT OR REPLACE INTO night VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                       arguments: [night.id, night.start, night.end, night.day.daysSince1970, night.isNap, deleted,
                                   night.score, night.asleepMinutes, try JSONEncoder().encode(night), next()])
    }

    // MARK: Activities

    /// Nil when the recording says nothing about when it was.
    private static func summary(of activity: Activity) -> ActivitySummary? {
        let sessions = activity.sessions
        let first = sessions.first
        guard let start = first?.start ?? (activity.track.isEmpty ? nil : activity.track.time(at: 0)) else {
            return nil
        }
        func sum<Value: AdditiveArithmetic>(_ value: (ActivitySession) -> Value?) -> Value? {
            let values = sessions.compactMap(value)
            return values.isEmpty ? nil : values.reduce(.zero, +)
        }
        let timed = sum { $0.timerTime ?? $0.elapsedTime } ?? (activity.track.isEmpty ? 0
            : activity.track.time(at: activity.track.count - 1).timeIntervalSince(activity.track.time(at: 0)))
        let weighted = sessions.compactMap { session in
            session.averageHeartRate.map { (rate: Double($0), time: session.timerTime ?? session.elapsedTime ?? 1) }
        }
        let time = weighted.reduce(0) { $0 + $1.time }
        return ActivitySummary(
            id: "act-\(Int(start.timeIntervalSince1970))",
            sport: sessions.count > 1 ? "multisport" : name(of: first?.sport),
            subSport: sessions.count == 1 ? first?.subSport : nil, name: first?.name,
            start: Int(start.timeIntervalSince1970), duration: Int(timed.rounded()), distance: sum(\.distance),
            calories: sum(\.calories),
            averageHeartRate: time > 0 ? Int((weighted.reduce(0) { $0 + $1.rate * $1.time } / time).rounded()) : nil,
            maximumHeartRate: sessions.compactMap(\.maximumHeartRate).max(), ascent: sum(\.ascent),
            descent: sum(\.descent))
    }

    /// Enters an activity as the watch tells it, with what the person changed. False if the person removed it.
    @discardableResult
    mutating func addActivity(_ summary: ActivitySummary, file: String) throws -> Bool {
        var summary = summary
        if let edit = try Row.fetchOne(db, sql: "SELECT name, removed FROM edit WHERE activity = ?", arguments: [summary.id]) {
            guard !(edit[1] as Bool) else { return false }
            try db.execute(sql: "UPDATE edit SET own = ? WHERE activity = ?", arguments: [summary.name, summary.id])
            summary.name = edit[0] ?? summary.name
        }
        if let data = try Data.fetchOne(db, sql: "SELECT record FROM activity WHERE id = ?", arguments: [summary.id]),
           try JSONDecoder().decode(ActivitySummary.self, from: data) == summary {
            try db.execute(sql: "UPDATE activity SET file = ? WHERE id = ?", arguments: [file, summary.id])
            return true
        }
        try db.execute(sql: "INSERT OR REPLACE INTO activity VALUES (?, ?, ?, ?, ?)",
                       arguments: [summary.id, summary.start, file, try JSONEncoder().encode(summary), next()])
        try db.execute(sql: "DELETE FROM gone WHERE activity = ?", arguments: [summary.id])
        return true
    }

    /// Takes an activity out; that it is gone is a change like any other.
    mutating func removeActivity(_ id: String) throws {
        try db.execute(sql: "DELETE FROM activity WHERE id = ?", arguments: [id])
        try db.execute(sql: "DELETE FROM way WHERE activity = ?", arguments: [id])
        try db.execute(sql: "DELETE FROM effort WHERE activity = ?", arguments: [id])
        try db.execute(sql: "INSERT OR REPLACE INTO gone VALUES (?, ?)", arguments: [id, next()])
    }

    /// Its line for a map: a recording is far too slow to be read for that.
    private func keepWay(_ track: Track?, of activity: ActivitySummary) throws {
        guard let line = track.map({ Way.line(of: $0, sport: activity.sport) }), !line.isEmpty else { return }
        try db.execute(sql: "INSERT OR REPLACE INTO way VALUES (?, ?)", arguments: [activity.id, WatchStore.pack(line)])
    }

    /// The names of the FIT profile.
    private static func name(of sport: Sport?) -> String {
        switch sport {
        case .running: "running"
        case .cycling: "cycling"
        case .fitnessEquipment: "fitness_equipment"
        case .swimming: "swimming"
        case .training: "training"
        case .walking: "walking"
        case .mountaineering: "mountaineering"
        case .hiking: "hiking"
        case .multisport: "multisport"
        case .generic, nil: "generic"
        case let other?: "sport_\(other.rawValue)"
        }
    }
}
