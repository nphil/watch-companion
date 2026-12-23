import Foundation
import WatchData
import WatchStore

extension Pages {
    /// The ring with the weeks around `minute`. What `old` holds is kept, unless `isNew` says that data arrived.
    public func ring(around minute: Double?, keeping old: Ring, isNew: Bool) throws -> Ring {
        var ring = old
        if isNew || ring.range == nil {
            ring.range = try range()
            ring.newest = try newest(ring.range)
        }
        guard let range = ring.range else { return Ring() }
        let day = Clock.day(of: minute ?? range.upperBound)
        var wanted = Set((day - 3...day + 1).map(Ring.week))
        if isNew { wanted.formUnion(old.weeks.keys) }
        let oldest = Ring.week(Clock.day(of: range.lowerBound)), last = Ring.week(Clock.day(of: range.upperBound) + 1)
        let place = try place()
        for week in wanted where week >= oldest && week <= last && (isNew || ring.weeks[week] == nil) {
            ring.weeks[week] = try self.week(week * 7, place: place, range: range)
        }
        return ring
    }

    private func range() throws -> ClosedRange<Double>? {
        guard let last = try store.latest(.heartRate) ?? store.latest(.steps) else { return nil }
        let metric: Metric = try store.latest(.heartRate) == nil ? .steps : .heartRate
        // The first day that has any, then its first reading: nothing is read that is not needed.
        let from = last.time - 3650 * 86400
        let firstDay = try store.buckets(metric, from: from, to: last.time + 1, count: 3651).first?.start ?? last.time
        let first = try store.samples(metric, from: firstDay - 86400, to: firstDay + 2 * 86400).first?.time ?? last.time
        let offsets = try offsets(days: first / 86400..<last.time / 86400 + 1)
        let low = offsets.minute(first), high = offsets.minute(last.time)
        return low...max(low, high.rounded(.down))
    }

    private func newest(_ range: ClosedRange<Double>?) throws -> [Measure: Float] {
        var result: [Measure: Float] = [:]
        guard let range else { return result }
        for (measure, metric) in [(Measure.heart, Metric.heartRate), (.energy, .bodyBattery), (.stress, .stress)] {
            guard let point = try store.latest(metric) else { continue }
            // An older one is a value of its own moment, not of now.
            if Clock.minute(point.time, offset: try offsetNow()) > range.upperBound - 20 { result[measure] = Float(point.value) }
        }
        return result
    }

    /// One week, with the evening before it: a night begins there.
    func week(_ first: Int, place: Place?, range: ClosedRange<Double>) throws -> RingWeek {
        let days = first - 1..<first + 7
        let offsets = try offsets(days: days)
        let count = days.count * RingWeek.perDay, extra = RingWeek.perDay
        let origin = Double(days.lowerBound) * 1440

        struct Average { var sum: Float = 0, count: Float = 0, offset = 0 }
        func index(_ utc: Int) -> Int? {
            let place = Int(((offsets.minute(utc) - origin) / Double(RingWeek.step)).rounded(.down))
            return place >= 0 && place < count ? place : nil
        }
        func averages(_ metric: Metric, and more: [(utc: Int, value: Float)] = []) throws -> [Float] {
            var sums = [Average](repeating: Average(), count: count)
            func add(_ utc: Int, _ value: Float) {
                guard let i = index(utc) else { return }
                // When the clocks go back an hour comes twice: the second one is shown.
                let offset = offsets.offset(at: utc)
                if sums[i].offset != offset { sums[i] = Average(offset: offset) }
                sums[i].sum += value
                sums[i].count += 1
            }
            for point in try points(metric, days: days) { add(point.time, Float(point.value)) }
            for point in more { add(point.utc, point.value) }
            return sums.map { $0.count == 0 ? .nan : $0.sum / $0.count }
        }
        /// A running total at the end of each step, and what was added in it. The first total of a day counts from zero.
        func total(_ metric: Metric) throws -> (soFar: [Float], added: [Float]) {
            var soFar = [Float](repeating: .nan, count: count)
            for point in try points(metric, days: days) {
                if let i = index(point.time) { soFar[i] = max(soFar[i].isNaN ? 0 : soFar[i], Float(point.value)) }
            }
            var added = [Float](repeating: .nan, count: count)
            var reached: Float = 0
            for i in 0..<count {
                if i % RingWeek.perDay == 0 { reached = 0 }
                if !soFar[i].isNaN { added[i] = max(soFar[i] - reached, 0); reached = max(reached, soFar[i]) }
                soFar[i] = reached
            }
            return (soFar, added)
        }

        var week = RingWeek(first: first)
        let end = (days.upperBound + 1) * 86400
        let activities = try store.activities(before: end, limit: 400).filter {
            $0.start + $0.duration > (days.lowerBound - 1) * 86400
        }
        let measured = try activities.flatMap { try self.recorded($0).heart.map { (utc: $0.key * 60, value: $0.value) } }
        let heart = try averages(.heartRate, and: measured)
        var energy = try averages(.bodyBattery)
        let stress = try averages(.stress)
        // The body's battery moves slowly: a reading holds until the next one while the watch is worn.
        var held: (value: Float, at: Int)?
        for i in 0..<count {
            if !energy[i].isNaN { held = (energy[i], i) }
            else if let last = held, i - last.at <= 18, !heart[i].isNaN { energy[i] = last.value }
        }
        let steps = try total(.steps)
        // A total is written when it changes: a worn watch without one stood still.
        var added = steps.added
        for i in 0..<count where added[i].isNaN && !heart[i].isNaN { added[i] = 0 }

        week.heart = Array(heart[extra...])
        week.energy = Array(energy[extra...])
        week.stress = Array(stress[extra...])
        week.steps = Array(added[extra...])
        week.stepsSoFar = Array(steps.soFar[extra...])
        week.floorsSoFar = Array(try total(.floors).soFar[extra...])
        week.caloriesSoFar = Array(try total(.activeCalories).soFar[extra...])

        for activity in activities {
            // Pauses count: the ring shows when the person was out.
            let start = offsets.minute(activity.start)
            let length = max(Double(activity.duration), Double(try self.recorded(activity).heart.keys.max().map {
                $0 * 60 - activity.start
            } ?? 0)) / 60
            week.doing.append(Stretch(Doing(sport: activity.sport), start, start + length))
        }
        week.doing.sort { $0.start < $1.start }

        for day in first...first + 7 {
            let night = try night(on: day).map { Self.slept($0, offsets) }
            if let night { week.sleep.append(night) }
            guard day < first + 7 else { continue }
            if let night {
                week.nights[day - first] = .slept(night)
            } else if let gap = Self.gap(heart, night: (day - days.lowerBound) * RingWeek.perDay) {
                let from = origin + Double(gap.lowerBound * RingWeek.step), to = origin + Double(gap.upperBound * RingWeek.step)
                if from > range.lowerBound, to < range.upperBound { week.nights[day - first] = .notWorn(from: from, to: to) }
            }
            if let record = try store.day(LocalDay(daysSince1970: day)), let whole = record.totalCalories {
                let passed = Double(record.asOf - (day * 86400 - record.utcOffset) + 1) / 86400
                if passed > 0 { week.resting[day - first] = Float(Double(whole - (record.activeCalories ?? 0)) / min(passed, 1)) }
            }
        }
        if let place {
            for day in days {
                let noon = day * 86400 + 43200 - offsets.otherwise
                guard let sun = Sun.daylight(day: day, at: place, offset: offsets.offset(at: noon)) else { continue }
                week.daylight.append(Stretch(true, sun.rise, sun.set))
            }
        }
        return week
    }

    /// The hours without a reading in the middle of a night, if they were at least three. `night` is the index of
    /// the midnight in it.
    static func gap(_ heart: [Float], night midnight: Int) -> Range<Int>? {
        let perHour = 60 / RingWeek.step
        var best: Range<Int>?
        var i = max(midnight - 6 * perHour, 0)
        let end = min(midnight + 6 * perHour, heart.count)
        while i < end {
            guard heart[i].isNaN else { i += 1; continue }
            var from = i, to = i
            while from > 0, heart[from - 1].isNaN { from -= 1 }
            while to < heart.count, heart[to].isNaN { to += 1 }
            if to - from >= 3 * perHour, to - from > best?.count ?? 0 { best = from..<to }
            i = to + 1
        }
        return best
    }
}
