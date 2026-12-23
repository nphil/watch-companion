import Foundation
import WatchData
import WatchStore

/// What the stored data says about today, to compare with the watch's own screens.
struct Readings: Sendable {
    var steps, heartRate, restingHeartRate, stress, bodyBattery, sleepMinutes: Int?
    var newest: Date?

    init(_ store: WatchStore) throws {
        let today = LocalDay(.now, utcOffset: TimeZone.current.secondsFromGMT())
        let day = try store.day(today)
        (steps, restingHeartRate) = (day?.steps, day?.restingHeartRate)
        let heart = try store.latest(.heartRate)
        heartRate = heart.map { Int($0.value) }
        newest = heart.map { Date(timeIntervalSince1970: Double($0.time)) }
        stress = try store.latest(.stress).map { Int($0.value) }
        bodyBattery = try store.latest(.bodyBattery).map { Int($0.value) }
        // The newest night; today's may not be there yet.
        var night = try store.nights(on: today).last { !$0.isNap }
        if night == nil {
            night = try store.nights(on: LocalDay(daysSince1970: today.daysSince1970 - 1)).last { !$0.isNap }
        }
        sleepMinutes = night?.asleepMinutes
    }
}
