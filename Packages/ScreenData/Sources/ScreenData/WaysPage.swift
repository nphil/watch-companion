import Foundation
import WatchStore

/// Everywhere somebody has been: the line of every activity that has one, for the map of them all.
public struct WaysPage: Sendable {
    /// One activity and where it went, thinned for a map.
    public struct Walk: Sendable {
        public var row: ActivityRow
        public var line: [Place]

        public init(row: ActivityRow, line: [Place]) { (self.row, self.line) = (row, line) }
    }

    public struct Box: Equatable, Sendable {
        public var south, west, north, east: Double

        public init(south: Double, west: Double, north: Double, east: Double) {
            (self.south, self.west, self.north, self.east) = (south, west, north, east)
        }

        func joined(_ other: Box) -> Box {
            Box(south: min(south, other.south), west: min(west, other.west),
                north: max(north, other.north), east: max(east, other.east))
        }

        /// Metres of air on every side.
        func wider(_ metres: Double) -> Box {
            let up = metres / Self.degree, across = up / max(cos((south + north) / 2 * .pi / 180), 0.05)
            return Box(south: south - up, west: west - across, north: north + up, east: east + across)
        }

        func holds(_ place: Place) -> Bool {
            south <= place.latitude && place.latitude <= north && west <= place.longitude && place.longitude <= east
        }

        static let degree = 111_195.0
    }

    public struct Way: Identifiable, Sendable {
        public var row: ActivityRow
        public var line: [Place]
        /// Its parts that had been walked twice or more before it: they are drawn a second time, stronger.
        public var again: [[Place]]
        /// Its place in `months`.
        public var month: Int
        public var box: Box

        public var id: String { row.id }
    }

    /// Oldest first.
    public var ways: [Way] = []
    /// The year of the first of them.
    public var firstYear = 0
    /// Minutes under way in each month, from January of `firstYear` through December of the year of the last.
    public var months: [Double] = []
    /// Around all of them, and around where most are. Nil without any.
    public var all: Box?, home: Box?

    public var years: Int { months.count / 12 }

    /// `walks` in any order.
    public init(_ walks: [Walk]) {
        let sorted = walks.filter { $0.line.count > 1 }.sorted { ($0.row.start, $0.row.id) < ($1.row.start, $1.row.id) }
        guard let first = sorted.first, let last = sorted.last else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func when(_ day: Int) -> (year: Int, month: Int) {
            let parts = calendar.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(day) * 86400))
            return (parts.year ?? 1970, (parts.month ?? 1) - 1)
        }
        firstYear = when(first.row.day).year
        months = Array(repeating: 0, count: (when(last.row.day).year - firstYear + 1) * 12)
        var covered = Covered()
        ways = sorted.map { walk in
            let day = when(walk.row.day)
            let month = min(max((day.year - firstYear) * 12 + day.month, 0), months.count - 1)
            months[month] += walk.row.length
            var box = Box(south: walk.line[0].latitude, west: walk.line[0].longitude,
                          north: walk.line[0].latitude, east: walk.line[0].longitude)
            for place in walk.line.dropFirst() {
                box.south = min(box.south, place.latitude)
                box.north = max(box.north, place.latitude)
                box.west = min(box.west, place.longitude)
                box.east = max(box.east, place.longitude)
            }
            return Way(row: walk.row, line: walk.line, again: covered.add(walk.line), month: month, box: box)
        }
        all = ways.dropFirst().reduce(ways[0].box) { $0.joined($1.box) }
        home = Self.densest(ways)
    }

    /// The ways within reach of a touch, of the months shown, newest first.
    public func near(_ place: Place, within metres: Double, months shown: ClosedRange<Int>) -> [Way] {
        let across = Box.degree * cos(place.latitude * .pi / 180)
        func off(_ point: Place) -> SIMD2<Double> {
            SIMD2((point.longitude - place.longitude) * across, (point.latitude - place.latitude) * Box.degree)
        }
        let reach = metres * metres
        return ways.reversed().filter { way in
            guard shown.contains(way.month), way.box.wider(metres).holds(place) else { return false }
            var from = off(way.line[0])
            for point in way.line.dropFirst() {
                let to = off(point), along = to - from, length = (along * along).sum()
                let share = length > 0 ? min(max(-(from * along).sum() / length, 0), 1) : 0
                let nearest = from + along * share
                if (nearest * nearest).sum() <= reach { return true }
                from = to
            }
            return false
        }
    }

    /// Where most of them are: not the whole world because of one week far away. By squares of about 20 km: the square
    /// that with its eight neighbours holds the most starts, and around all the ways that begin there.
    private static func densest(_ ways: [Way]) -> Box {
        struct Square: Hashable { var x, y: Int }
        func square(_ place: Place) -> Square {
            Square(x: Int((place.longitude / 0.2).rounded(.down)), y: Int((place.latitude / 0.2).rounded(.down)))
        }
        var counts: [Square: Int] = [:]
        for way in ways { counts[square(way.line[0]), default: 0] += 1 }
        func around(_ middle: Square) -> Int {
            var sum = 0
            for x in -1...1 {
                for y in -1...1 { sum += counts[Square(x: middle.x + x, y: middle.y + y)] ?? 0 }
            }
            return sum
        }
        // The same choice every time when two hold as many.
        let best = counts.keys.map { ($0, around($0), counts[$0] ?? 0) }
            .max { ($0.1, $0.2, $0.0.x, $0.0.y) < ($1.1, $1.2, $1.0.x, $1.0.y) }!.0
        let there = ways.filter { way in
            let start = square(way.line[0])
            return abs(start.x - best.x) <= 1 && abs(start.y - best.y) <= 1
        }
        return there.dropFirst().reduce(there[0].box) { $0.joined($1.box) }
    }

    /// Squares of the ground of about 40 m, and how many ways have passed each.
    private struct Covered {
        private var squares: [UInt64: (ways: Int32, last: Int32)] = [:]
        private var way: Int32 = 0

        /// Takes the next way, oldest first, and returns its parts that two or more had walked before it.
        mutating func add(_ line: [Place]) -> [[Place]] {
            way += 1
            var again: [[Place]] = []
            var run: [Place] = []
            // Square rows are 40 m high; their width in degrees is that of the row, the same for every way.
            let size = 40 / Box.degree
            var row = Int.min, across = 1.0
            for (from, to) in zip(line, line.dropFirst()) {
                let up = to.latitude - from.latitude, side = to.longitude - from.longitude
                let metres = (up * up + pow(side * cos(from.latitude * .pi / 180), 2)).squareRoot() * Box.degree
                let steps = max(Int(metres / 20), 1)
                var often = 0
                for step in 0..<steps {
                    let share = (Double(step) + 0.5) / Double(steps)
                    let y = Int(((from.latitude + up * share) / size).rounded(.down))
                    if y != row { (row, across) = (y, cos((Double(y) + 0.5) * size * .pi / 180) / size) }
                    let x = Int(((from.longitude + side * share) * across).rounded(.down))
                    let key = UInt64(UInt32(truncatingIfNeeded: x)) << 32 | UInt64(UInt32(truncatingIfNeeded: y))
                    var square = squares[key] ?? (0, 0)
                    let before = square.ways - (square.last == way ? 1 : 0)
                    if before >= 2 { often += 1 }
                    if square.last != way {
                        square = (square.ways + 1, way)
                        squares[key] = square
                    }
                }
                if often * 2 > steps {
                    if run.isEmpty { run.append(from) }
                    run.append(to)
                } else if !run.isEmpty {
                    again.append(run)
                    run = []
                }
            }
            if !run.isEmpty { again.append(run) }
            return again
        }
    }
}

extension Words {
    /// "Mar 4, 2021": a day that may be years back. The days of this year go without one.
    public func when(_ day: Int, today: Int) -> String {
        let date = Date(timeIntervalSince1970: Double(day) * 86400 + 43200)
        let now = Date(timeIntervalSince1970: Double(today) * 86400 + 43200)
        var format = Date.FormatStyle.dateTime.month(.abbreviated).day().locale(locale)
        var year = Date.FormatStyle.dateTime.year()
        (format.timeZone, year.timeZone) = (.gmt, .gmt)
        if date.formatted(year) != now.formatted(year) { format = format.year() }
        return today - day < 7 ? self.day(day, today: today) : date.formatted(format)
    }

    /// "March 2021": the month `index` months after January of `year`.
    public func month(_ index: Int, of year: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(from: DateComponents(year: year, month: index + 1, day: 15)) ?? .now
        var format = Date.FormatStyle.dateTime.month(.wide).year().locale(locale)
        format.timeZone = .gmt
        return date.formatted(format)
    }
}

extension Pages {
    /// Whether there is anything for the map of all ways.
    public func hasWays() throws -> Bool { try store.hasWays() }

    /// Every activity that has a line, with what a list says about it.
    public func walks() throws -> [WaysPage.Walk] {
        let ways = try store.ways()
        guard let newest = ways.first, let oldest = ways.last else { return [] }
        let offsets = try offsets(days: oldest.start / 86400..<newest.start / 86400 + 1)
        let summaries = Dictionary(try store.activities(limit: Int.max).map { ($0.id, $0) }) { first, _ in first }
        return ways.compactMap { way in
            summaries[way.id].map { summary in
                WaysPage.Walk(row: ActivityRow(summary, offsets: offsets),
                              line: way.line.map { Place(latitude: $0.latitude, longitude: $0.longitude) })
            }
        }
    }

    public func ways() throws -> WaysPage { WaysPage(try walks()) }
}
