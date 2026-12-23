import Foundation
import WatchData
import WatchStore

public struct ActivityRow: Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var doing: Doing
    /// The watch's own name for it.
    public var name: String?
    public var start: Double
    /// Minutes.
    public var length: Double
    /// Metres.
    public var distance: Double?
    public var calories: Int?
    public var averageHeart: Int?
    public var highestHeart: Int?
    /// Metres.
    public var climb: Int?

    public var day: Int { Clock.day(of: start) }
    public var end: Double { start + length }

    /// How much it took, 0 to 1: time weighted by how far the heart was above rest.
    public var effort: Double {
        let share = min(max(Double((averageHeart ?? 95) - 50) / 135, 0.1), 1)
        return min(length * share * 0.64 * exp(1.92 * share) / 320, 1)
    }

    init(_ activity: ActivitySummary, offsets: ClockOffsets) {
        id = activity.id
        doing = Doing(sport: activity.sport)
        name = activity.name.flatMap { $0.isEmpty ? nil : $0 }
        start = offsets.minute(activity.start)
        length = Double(activity.duration) / 60
        // A few metres are the watch looking for its place, not a way.
        distance = activity.distance.flatMap { $0 >= 50 ? $0 : nil }
        calories = activity.calories
        averageHeart = activity.averageHeartRate
        highestHeart = activity.maximumHeartRate
        climb = activity.ascent
    }
}

/// How hard the heart worked, in the person's own zones.
public enum Effort: Int, CaseIterable, Sendable {
    case easy, steady, hard, veryHard
}

/// One activity along its way: by distance where there is a route, by time where there is none.
public struct ActivityPage: Equatable, Sendable {
    public struct Bar: Equatable, Sendable {
        /// 0 to 1: height above the lowest point, or heart rate.
        public var height: Float
        public var effort: Effort
    }

    public struct Moment: Equatable, Sendable {
        public var minute: Double
        public var heart: Int?
        /// Metres.
        public var distance: Double?
        public var elevation: Double?
        public var place: Place?
    }

    public var row: ActivityRow
    /// Empty without a position.
    public var route: [Place]
    /// Minutes in each zone; empty without a heart rate.
    public var zones: [Effort: Double]
    /// Metres a second.
    public var averageSpeed: Double?
    /// Many moments, evenly along the way.
    public var moments: [Moment]
    var limits: [Int]
    var ends: ClosedRange<Double>

    public var hasRoute: Bool { route.count > 1 }

    /// A place along the way, 0 to 1.
    public func moment(at share: Double) -> Moment? {
        guard !moments.isEmpty else { return nil }
        let place = min(max(share, 0), 1) * Double(moments.count - 1), i = Int(place)
        let a = moments[i], b = moments[min(i + 1, moments.count - 1)], rest = place - Double(i)
        func between(_ x: Double?, _ y: Double?) -> Double? { x.flatMap { x in y.map { x + ($0 - x) * rest } } ?? x ?? y }
        return Moment(
            minute: a.minute + (b.minute - a.minute) * rest, heart: rest < 0.5 ? a.heart ?? b.heart : b.heart ?? a.heart,
            distance: between(a.distance, b.distance), elevation: between(a.elevation, b.elevation),
            place: a.place.flatMap { a in
                b.place.map { b in
                    Place(latitude: a.latitude + (b.latitude - a.latitude) * rest,
                          longitude: a.longitude + (b.longitude - a.longitude) * rest)
                }
            } ?? a.place ?? b.place)
    }

    public func bars(_ count: Int) -> [Bar] {
        guard !moments.isEmpty else { return [] }
        return (0..<count).compactMap { i in
            guard let moment = moment(at: (Double(i) + 0.5) / Double(count)) else { return nil }
            let value = hasRoute ? moment.elevation : moment.heart.map(Double.init)
            let height = value.map { ($0 - ends.lowerBound) / max(ends.upperBound - ends.lowerBound, 1) } ?? 0
            return Bar(height: Float(min(max(height, 0), 1)), effort: moment.heart.map(effort) ?? .easy)
        }
    }

    func effort(_ heart: Int) -> Effort { Effort(rawValue: limits.count { heart >= $0 }) ?? .veryHard }
}

extension Pages {
    /// The newest activity first.
    public func activities(before: Int = .max, limit: Int) throws -> [ActivityRow] {
        try store.activities(before: before, limit: limit).map { activity in
            let day = activity.start / 86400
            return ActivityRow(activity, offsets: try offsets(days: day..<day + 1))
        }
    }

    static let momentCount = 600

    public func activity(_ id: String) throws -> ActivityPage? {
        guard let summary = try store.activity(id: id), let recording = try store.recording(ofActivity: id) else { return nil }
        let day = summary.start / 86400
        let offsets = try offsets(days: day..<day + 1)
        let row = ActivityRow(summary, offsets: offsets)
        let track = recording.track
        // The tops of zones 1, 2 and 3 part the four; without them, those of a heart that reaches 185.
        var limits = [112, 130, 148]
        let own = recording.sessions.lazy.compactMap(\.heartRateZones).first?.upperLimits ?? []
        if own.count >= 4, own[1] > 60, own[1] < own[2], own[2] < own[3] { limits = Array(own[1...3]) }

        var page = ActivityPage(row: row, route: [], zones: [:], moments: [], limits: limits, ends: 0...1)
        guard track.count > 1 else { return page }
        var places: [Int] = []
        var seconds: [Effort: Double] = [:]
        for i in 0..<track.count {
            if track.latitude(at: i) != nil, track.longitude(at: i) != nil { places.append(i) }
            if let heart = track.heartRate(at: i), i + 1 < track.count {
                // A hole in the recording is not time spent in a zone.
                let time = track.time(at: i + 1).timeIntervalSince(track.time(at: i))
                seconds[page.effort(heart), default: 0] += time > 30 ? 1 : time
            }
        }
        page.zones = seconds.mapValues { $0 / 60 }
        let isRoute = places.count > 10 && (row.distance ?? 0) > 100
        if isRoute {
            let every = max(1, places.count / 700)
            var kept = places.enumerated().filter { $0.offset % every == 0 }.map(\.element)
            if kept.last != places.last { kept.append(places.last!) }
            page.route = kept.map { Place(latitude: track.latitude(at: $0)!, longitude: track.longitude(at: $0)!) }
        }

        // Moments evenly along the distance or the time, found by walking through the points once.
        func along(_ i: Int) -> Double? {
            isRoute ? track.distance(at: i) : track.time(at: i).timeIntervalSince(track.time(at: 0))
        }
        let known = (0..<track.count).filter { along($0) != nil }
        guard known.count > 1, let whole = along(known.last!), whole > 0 else { return page }
        var next = 0
        var heart: Int?, elevation: Double?, distance: Double?, place: Place?
        for step in 0..<Self.momentCount {
            let want = whole * Double(step) / Double(Self.momentCount - 1)
            while next < known.count, along(known[next])! <= want || next == 0 {
                let i = known[next]
                heart = track.heartRate(at: i) ?? heart
                elevation = track.altitude(at: i) ?? elevation
                distance = track.distance(at: i) ?? distance
                if let a = track.latitude(at: i), let b = track.longitude(at: i) { place = Place(latitude: a, longitude: b) }
                next += 1
            }
            let i = known[max(next - 1, 0)]
            let utc = track.time(at: i).timeIntervalSince1970
            page.moments.append(ActivityPage.Moment(
                minute: utc / 60 + Double(offsets.offset(at: Int(utc))) / 60, heart: heart,
                distance: isRoute ? want : distance, elevation: elevation, place: isRoute ? place : nil))
        }
        // What came before the first reading of a kind is that first reading.
        if let first = page.moments.first(where: { $0.heart != nil })?.heart {
            for i in page.moments.indices { if page.moments[i].heart == nil { page.moments[i].heart = first } else { break } }
        }
        if let first = page.moments.first(where: { $0.elevation != nil })?.elevation {
            for i in page.moments.indices { if page.moments[i].elevation == nil { page.moments[i].elevation = first } else { break } }
        }
        if isRoute {
            let heights = page.moments.compactMap(\.elevation)
            // Flat ground stays low: a full bar is at least thirty metres.
            if let low = heights.min(), let high = heights.max() { page.ends = low...max(high, low + 30) }
        } else {
            page.ends = 55...175
        }
        let moving = recording.sessions.compactMap(\.averageSpeed).first
        page.averageSpeed = moving ?? row.distance.flatMap { row.length > 0 ? $0 / (row.length * 60) : nil }
        return page
    }
}
