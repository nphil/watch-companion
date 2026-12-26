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

    /// What a slope feels like on foot, up or down: over 6, 12 and 20 %.
    public init(slope: Double) {
        self = switch slope {
        case ..<0.06: .easy
        case ..<0.12: .steady
        case ..<0.2: .hard
        default: .veryHard
        }
    }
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
    /// Quantities along the way, each with its own scale.
    public var strips: [Strip] = []
    /// Where the recording paused along the way, 0 to 1.
    public var breaks: [Double] = []
    /// Every mile or kilometre; empty where there is nothing to cut.
    public var splits: [Split] = []
    /// The laps the person pressed.
    public var laps: [Split] = []
    public var facts = ActivityFacts()
    /// Metres from start to end where the page runs by distance, else 0: it then runs by time.
    public var metres = 0.0
    /// The name the watch gave the recording, which a new name does not change.
    public var recordedName: String?
    /// Where the person stood, in order. Only along a way.
    public var stops: [Stop] = []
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

    /// `unit`: the metres of one split, a mile or a kilometre.
    public func activity(_ id: String, unit: Double = Words().isImperial ? 1609.344 : 1000) throws -> ActivityPage? {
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
        page.facts = ActivityFacts(recording.sessions, row: row)
        page.recordedName = recording.sessions.first?.name
        guard track.count > 1 else {
            page.laps = Split.laps(recording.laps, hasWay: row.distance != nil)
            return page
        }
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

        // A way whose points say no distance runs by time.
        let byDistance = isRoute && (0..<track.count).contains { (track.distance(at: $0) ?? 0) > 0 }
        let line = TrackLine(track, pauses: recording.pauses, byDistance: byDistance)
        let hasWay = row.distance != nil
        if hasWay && row.doing != .swimming { page.splits = Split.along(line, track: track, unit: unit) }
        page.laps = Split.laps(recording.laps, hasWay: hasWay && row.doing != .swimming)
        if isRoute {
            page.metres = line.metres.last ?? 0
            page.stops = stops(track, places: places, pauses: recording.pauses, offsets: offsets)
            let stopped = page.stops.reduce(0) { $0 + $1.seconds }
            if stopped >= 60 {
                page.facts.stopped = stopped
                let breaks = page.stops.count(where: \.isBreak)
                if breaks > 0 { page.facts.breaks = breaks }
            }
            var heights: [Double] = [], along: [Double] = []
            for i in 0..<track.count {
                guard let height = track.altitude(at: i), !line.metres.isEmpty else { continue }
                heights.append(height)
                along.append(line.metres[i])
            }
            page.facts.highest = heights.max()
            page.facts.lowest = heights.min()
            page.facts.longestClimb = Climb.longest(heights: heights, metres: along)
        }
        if !line.shares.isEmpty {
            page.breaks = line.breaks
            page.strips = strips(track, line, page)
        }

        // Moments evenly along the distance or the time, found by walking through the points once.
        func along(_ i: Int) -> Double? {
            byDistance ? track.distance(at: i) : track.time(at: i).timeIntervalSince(track.time(at: 0))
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
                distance: byDistance ? want : distance, elevation: elevation, place: isRoute ? place : nil))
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
        page.averageSpeed = page.facts.averageSpeed
        return page
    }

    private func stops(_ track: Track, places: [Int], pauses: [DateInterval], offsets: ClockOffsets) -> [Stop] {
        let fixes = places.map {
            Stop.Fix(time: track.time(at: $0).timeIntervalSince1970,
                     place: Place(latitude: track.latitude(at: $0)!, longitude: track.longitude(at: $0)!),
                     distance: track.distance(at: $0))
        }
        let paused = pauses.map { (from: $0.start.timeIntervalSince1970, to: $0.end.timeIntervalSince1970) }
        return Stop.spans(fixes, pauses: paused).map { span in
            let start = span.from / 60 + Double(offsets.offset(at: Int(span.from))) / 60
            return Stop(start: start, seconds: span.to - span.from, place: span.place)
        }
    }

    /// Every strip from one walk through the points.
    private func strips(_ track: Track, _ line: TrackLine, _ page: ActivityPage) -> [Strip] {
        let doing = page.row.doing
        let isOnFoot = [.running, .walking, .hiking].contains(doing)
        let speeds = isOnFoot || doing == .cycling ? line.speeds(standing: doing == .cycling ? 1 : 0.4) : []
        var heart = Bins(), speed = Bins(), height = Bins(), cadence = Bins(), power = Bins(), temperature = Bins()
        for i in 0..<track.count {
            let place = Bins.place(line.shares[i])
            heart.add(track.heartRate(at: i).map(Float.init), at: place)
            speed.add(speeds.isEmpty ? nil : speeds[i], at: place)
            height.add(track.altitude(at: i).map(Float.init), at: place)
            // A watch counts one foot; people count steps.
            cadence.add(track.cadence(at: i).flatMap { $0 > 0 ? Float($0 * (isOnFoot ? 2 : 1)) : nil }, at: place)
            power.add(track.power(at: i).map(Float.init), at: place)
            temperature.add(track.temperature(at: i).map(Float.init), at: place)
        }
        let byDistance = page.metres > 0
        var out: [Strip] = []
        func add(_ kind: Strip.Kind, _ bins: Bins, least: Double, clips: Bool = false) {
            guard let values = bins.values(filling: true) else { return }
            var sorted = values.compactMap { $0 }.sorted()
            guard !sorted.isEmpty else { return }
            // A speed spike of a lost signal must not flatten the whole strip.
            if clips { sorted = Array(sorted[sorted.count / 50...(sorted.count - 1 - sorted.count / 50)]) }
            let low = Double(sorted[0]), high = Double(sorted[sorted.count - 1])
            var strip = Strip(kind: kind, values: values, low: low, high: high, least: least)
            if kind == .heart {
                var effort = Effort.easy
                strip.efforts = values.map { value in
                    if let value { effort = page.effort(Int(value)) }
                    return effort
                }
            }
            if kind == .height, byDistance { strip.slopes = Self.slopes(values, metres: page.metres) }
            out.append(strip)
        }
        add(.heart, heart, least: 20)
        add(.speed, speed, least: 0.5, clips: true)
        add(.height, height, least: 30)
        add(.cadence, cadence, least: 10)
        add(.power, power, least: 20)
        add(.temperature, temperature, least: 4)
        return out
    }

    /// Rise over run around each value of a height strip.
    private static func slopes(_ heights: [Float?], metres: Double) -> [Double] {
        let each = metres / Double(Strip.count), reach = 4
        return heights.indices.map { i in
            let a = max(i - reach, 0), b = min(i + reach, heights.count - 1)
            guard let low = heights[a], let high = heights[b], b > a else { return 0 }
            return abs(Double(high - low)) / (Double(b - a) * each)
        }
    }
}

extension Pages {
    /// The other times this way was walked, run or ridden. Nil for the first.
    public func history(ofActivity id: String) throws -> WayHistory? {
        guard let summary = try store.activity(id: id), let line = try store.way(ofActivity: id) else { return nil }
        let others = try store.ways().filter { $0.sport == summary.sport && $0.id != id }
        let found = SameWay.matches(line, among: others)
        guard !found.isEmpty else { return nil }
        let all = try ([id] + found).compactMap { try store.activity(id: $0) }.sorted { $0.start > $1.start }
        let times = try all.map { activity in
            let day = activity.start / 86400
            let row = ActivityRow(activity, offsets: try offsets(days: day..<day + 1))
            return WayHistory.Time(id: activity.id, day: row.day, length: row.length)
        }
        return WayHistory(times: times, current: id)
    }

    /// Another name; nil or empty brings the watch's own back.
    public func rename(activity id: String, to name: String?) throws { try store.rename(activity: id, to: name) }

    public func remove(activity id: String) throws { try store.remove(activity: id) }

    /// The row of one activity, for a page that changed it.
    public func row(ofActivity id: String) throws -> ActivityRow? {
        guard let activity = try store.activity(id: id) else { return nil }
        let day = activity.start / 86400
        return ActivityRow(activity, offsets: try offsets(days: day..<day + 1))
    }
}
