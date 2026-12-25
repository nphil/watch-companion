import Foundation
import WatchData
import WatchStore

/// The three years as the store holds them, and the recording of each of their activities.
extension SampleYears {
    func history(_ world: SampleWorld) -> MadeHistory {
        var made = MadeHistory()
        let offset = SampleWorld.offset
        func utc(_ minute: Double) -> Int { world.midnight + Int(minute) * 60 }
        let hrv = Dictionary(uniqueKeysWithValues: nights.map { ($0.day, $0.variability) })
        var readings: (heart: [Point], stress: [Point], energy: [Point], steps: [Point], floors: [Point], calories: [Point])
            = ([], [], [], [], [], [])
        for day in days where day.isWorn {
            let midnight = Double(day.day * 1440), end = utc(midnight + 1435)
            var record = DayRecord(day: LocalDay(daysSince1970: (world.midnight + offset) / 86400 + day.day),
                                   utcOffset: offset, asOf: end)
            record.steps = day.steps
            record.distance = Double(day.steps) * 0.74
            record.activeCalories = day.calories
            record.totalCalories = 1757 + day.calories
            record.floors = day.floors
            record.intensityMinutes = day.moderate + 2 * day.vigorous
            record.restingHeartRate = day.resting
            record.stepGoal = 8000
            record.hrv = DayRecord.HRV(lastNight: hrv[day.day], weeklyAverage: day.variability, baselineLow: 52,
                                       baselineHigh: 71, status: .balanced)
            made.days.append(record)
            // A few readings that lie together give a day its lowest, average and highest.
            func add(_ series: inout [Point], _ hour: Double, _ values: [Double]) {
                for (i, value) in values.enumerated() {
                    series.append(Point(time: utc(midnight + hour * 60) + i * 60, value: value.rounded()))
                }
            }
            let resting = Double(day.resting), stress = day.stress, morning = day.morning
            add(&readings.heart, 12, [resting, resting + 24, resting + 52])
            add(&readings.stress, 12, [max(4, stress - 29), stress - 7, min(92, stress + 19)])
            add(&readings.energy, 7, [morning, morning * 0.8, morning * 0.4])
            readings.steps.append(Point(time: end, value: Double(day.steps)))
            readings.floors.append(Point(time: end, value: Double(day.floors)))
            readings.calories.append(Point(time: end, value: Double(day.calories)))
        }
        made.readings = [.heartRate: readings.heart, .stress: readings.stress, .bodyBattery: readings.energy,
                         .steps: readings.steps, .floors: readings.floors, .activeCalories: readings.calories]
        let worn = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0) })
        made.nights = nights.filter { $0.day <= Self.last + 1 }.map { night in
            var value = Night(start: utc(night.start), end: utc(night.end), utcOffset: offset)
            value.score = night.score
            value.stages = night.stages.map { Night.Stage(start: utc($0.start), end: utc($0.end), level: $0.level) }
            let day = worn[night.day]
            value.hrv = night.variability
            value.averageRespiration = (night.breathing * 10).rounded() / 10
            value.averageSpO2 = Double(night.oxygen)
            value.averageHeartRate = day.map { Double($0.resting + 4) }
            value.minimumHeartRate = day.map { $0.resting - 1 }
            value.averageStress = 14
            value.bodyBatteryStart = 28
            value.bodyBatteryEnd = day.map { Int($0.morning) }
            return value
        }
        made.activities = outings.indices.map { i in
            let outing = outings[i], start = utc(outing.start)
            var summary = ActivitySummary(id: "act-\(start)", sport: Self.name(outing.sport), start: start,
                                          duration: Int(outing.length * 60))
            summary.name = outing.name
            summary.distance = outing.miles.map { $0 * 1609.344 }
            summary.calories = outing.calories
            summary.averageHeartRate = outing.heart
            summary.maximumHeartRate = outing.highest
            summary.ascent = outing.climb.map { Int(Double($0) * 0.3048) }
            summary.descent = summary.ascent
            let route = route(of: i)
            let line = route.map { route in
                (0...120).map { step in
                    let place = route.place(at: Double(step) / 120)
                    return ActivityWay.Position(latitude: place.latitude, longitude: place.longitude)
                }
            }
            return MadeHistory.Outing(summary: summary, line: line ?? [], file: Array("past \(i)".utf8), key: "past \(i)")
        }
        made.load = weeks.map {
            let monday = (world.midnight + offset) / 86400 + $0.day - 6
            return WeekLoad(week: LocalDay(daysSince1970: monday), load: $0.load, optimal: $0.low...$0.high)
        }
        made.vo2Max = vo2Max.map { Point(time: utc(Double($0.day * 1440 + 18 * 60)), value: $0.value) }
        return made
    }

    private static func name(_ sport: Sport) -> String {
        switch sport {
        case .hiking: "hiking"
        case .running: "running"
        case .cycling: "cycling"
        case .walking: "walking"
        default: "training"
        }
    }

    private func route(of index: Int) -> Route? {
        let outing = outings[index]
        return outing.place.map {
            Route(miles: outing.miles!, climb: outing.climb!, seed: index % 17, around: ($0.latitude, $0.longitude), steps: 120)
        }
    }

    func recording(of index: Int, _ world: SampleWorld) -> Activity {
        let outing = outings[index], route = route(of: index)
        var activity = Activity()
        let ticks = Int(outing.length * 2)
        activity.track.reserveCapacity(ticks + 1)
        for tick in 0...ticks {
            let t = outing.start + Double(tick) / 2, share = Double(tick) / Double(ticks)
            let swing = 7 * sin(Double(tick) / 23 + Double(index)) + 4 * sin(Double(tick) / 7) - 24 * exp(-Double(tick) / 6)
            var point = TrackPoint(time: world.date(t), heartRate: min(outing.heart + Int(swing), outing.highest))
            if let miles = outing.miles { point.distance = share * miles * 1609.344 }
            if let place = route?.place(at: share) {
                (point.latitude, point.longitude, point.altitude) = (place.latitude, place.longitude, place.elevation)
            }
            activity.track.append(point)
        }
        activity.sessions = [ActivitySession(
            sport: outing.sport, name: outing.name, start: world.date(outing.start), elapsedTime: outing.length * 60,
            timerTime: outing.length * 60, distance: outing.miles.map { $0 * 1609.344 },
            ascent: outing.climb.map { Int(Double($0) * 0.3048) }, calories: outing.calories,
            averageHeartRate: outing.heart, maximumHeartRate: outing.highest)]
        return activity
    }
}
