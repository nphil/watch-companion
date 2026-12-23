import Foundation
import Synchronization
import WatchData
import WatchStore

/// Reads what the screens show. One for each store; call it away from the main thread. It remembers what it had to
/// take from whole recordings, which are slow to read.
public final class Pages: Sendable {
    let store: WatchStore
    /// Used where the watch gave no offset, in seconds.
    let phoneOffset: Int

    struct Recorded: Sendable {
        /// Average heart rate of each minute, by UTC minute.
        var heart: [Int: Float] = [:]
        var place: Place?
    }

    private let recorded = Mutex<[String: Recorded]>([:])

    public init(store: WatchStore, phoneOffset: Int = TimeZone.current.secondsFromGMT()) {
        self.store = store
        self.phoneOffset = phoneOffset
    }

    /// The readings of these days on the watch's clock, some hours more on both sides.
    func points(_ metric: Metric, days: Range<Int>) throws -> [Point] {
        try store.samples(metric, from: (days.lowerBound - 1) * 86400, to: (days.upperBound + 1) * 86400)
    }

    func offsets(days: Range<Int>) throws -> ClockOffsets {
        ClockOffsets(try points(.utcOffset, days: days.lowerBound - 2..<days.upperBound + 1),
                     otherwise: try store.latest(.utcOffset).map { Int($0.value) * 60 } ?? phoneOffset)
    }

    /// The offset the watch's clock has now.
    public func offsetNow() throws -> Int { try store.latest(.utcOffset).map { Int($0.value) * 60 } ?? phoneOffset }

    func recorded(_ activity: ActivitySummary) throws -> Recorded {
        if let known = recorded.withLock({ $0[activity.id] }) { return known }
        var result = Recorded()
        if let track = try store.recording(ofActivity: activity.id)?.track {
            var sums: [Int: (sum: Int, count: Int)] = [:]
            for i in 0..<track.count {
                if let rate = track.heartRate(at: i) {
                    let old = sums[Int(track.time(at: i).timeIntervalSince1970) / 60] ?? (0, 0)
                    sums[Int(track.time(at: i).timeIntervalSince1970) / 60] = (old.sum + rate, old.count + 1)
                }
                if result.place == nil, let latitude = track.latitude(at: i), let longitude = track.longitude(at: i) {
                    result.place = Place(latitude: latitude, longitude: longitude)
                }
            }
            result.heart = sums.mapValues { Float($0.sum) / Float($0.count) }
        }
        recorded.withLock { $0[activity.id] = result }
        return result
    }

    private static let placeKey = "screens.place"
    private struct KnownPlace: Codable { var activity: String; var place: Place? }

    /// Where the newest recording with a position began. Kept, so that a recording is read for it only once.
    func place() throws -> Place? {
        let known = try store.value(for: Self.placeKey)
            .flatMap { try? JSONDecoder().decode(KnownPlace.self, from: Data($0.utf8)) }
        let newest = try store.activities(limit: 30)
        var place = known?.place
        for activity in newest {
            if activity.id == known?.activity { break }
            if let found = try recorded(activity).place { place = found; break }
        }
        if let first = newest.first, first.id != known?.activity {
            let data = try JSONEncoder().encode(KnownPlace(activity: first.id, place: place))
            try store.set(String(decoding: data, as: UTF8.self), for: Self.placeKey)
        }
        return place
    }

    /// The main sleep that ended on a day; naps are not nights.
    func night(on day: Int) throws -> Night? {
        try store.nights(on: LocalDay(daysSince1970: day)).filter { !$0.isNap && !$0.stages.isEmpty }
            .max { $0.end - $0.start < $1.end - $1.start }
    }

    static func slept(_ night: Night, _ offsets: ClockOffsets) -> NightOfDay.Slept {
        let shift = Clock.minute(night.start, offset: night.utcOffset) - Double(night.start) / 60
        let stages = night.stages.compactMap { stage in
            SleepStage(stage.sleepLevel).map {
                Stretch($0, Double(stage.start) / 60 + shift, Double(stage.end) / 60 + shift)
            }
        }
        return NightOfDay.Slept(
            start: Double(night.start) / 60 + shift, end: Double(night.end) / 60 + shift, stages: stages,
            asleep: Double(night.asleepMinutes), score: night.score)
    }
}

extension SleepStage {
    init?(_ level: SleepLevel) {
        switch level {
        case .unmeasurable: return nil
        case .awake: self = .awake
        case .light: self = .light
        case .rem: self = .dreaming
        case .deep: self = .deep
        }
    }
}
