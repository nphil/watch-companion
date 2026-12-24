import WatchData
import WatchLink

/// One line as a file has it: a track, a course, a placemark's or a feature's line.
struct RouteLine {
    var name = "", kind = ""
    var points: [Route.Point] = []
    /// Marked places that belong to this line alone and go with it.
    var waypoints: [Route.Waypoint] = []

    mutating func add(_ point: Route.Point) {
        if let last = points.last, last.latitude == point.latitude, last.longitude == point.longitude {
            if last.height == nil { points[points.count - 1].height = point.height }
        } else {
            points.append(point)
        }
    }
}

/// What every format's reader hands its points to, and the rules they share.
struct RouteDraft {
    private static let most = 500_000
    /// Metres between the end of one line and the start of the next that still count as going on.
    private static let gap = 200.0

    /// Points and marked places seen so far.
    private var count = 0
    var isTooBig: Bool { count > Self.most }

    /// Nil for what is no place on the earth, and for everything past the most a file may hold.
    mutating func point(latitude: Double?, longitude: Double?, height: Double? = nil) -> Route.Point? {
        // A comparison with NaN is false, so it is dropped here too.
        guard let latitude, let longitude, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        count += 1
        guard !isTooBig else { return nil }
        return Route.Point(latitude: latitude, longitude: longitude,
                           height: height.flatMap { $0.isFinite ? $0 : nil })
    }

    /// The route of the lines of a file: those that go on from one another joined, and of what is left the longest.
    /// `name` is the file's own.
    func route(_ lines: [RouteLine], waypoints: [Route.Waypoint], name: String) -> Route? {
        guard !isTooBig else { return nil }
        let chain = Self.longest(Self.chains(lines), of: lines)
        guard let first = chain.first else { return nil }
        var joined = RouteLine(points: lines[first.line].points)
        if first.isTurned { joined.points.reverse() }
        for part in chain.dropFirst() {
            let more = lines[part.line].points
            if let start = part.isTurned ? more.last : more.first { joined.add(start) }
            if part.isTurned {
                joined.points.append(contentsOf: more.reversed().dropFirst())
            } else {
                joined.points.append(contentsOf: more.dropFirst())
            }
        }
        let points = joined.points
        guard points.count > 1 else { return nil }
        let parts = chain.map { lines[$0.line] }
        let names = parts.map { Cue.line($0.name) }.filter { !$0.isEmpty }
        let file = Cue.line(name)
        // Lines of different names that were joined are stages or streets: none of them names the whole way.
        let ownName = Set(names).count == 1 ? names.first : nil
        let chosen = ownName ?? (file.isEmpty ? names.first ?? "" : file)
        let kind = parts.lazy.map(\.kind).first { !$0.isEmpty } ?? ""
        return Route(name: chosen, sport: Self.sport(kind), points: points,
                     waypoints: waypoints + parts.flatMap(\.waypoints))
    }

    private struct Part {
        var line: Int
        var isTurned = false
    }

    /// The lines in the file's order, each put after the one before where it goes on from there, turned round if that
    /// is what fits: exports made from map data keep the order of the pieces but not their direction.
    private static func chains(_ lines: [RouteLine]) -> [[Part]] {
        var chains: [[Part]] = []
        var seen: [Int: [Int]] = [:]  // by number of points
        var start: Route.Point?, end: Route.Point?
        for (index, line) in lines.enumerated() {
            guard let from = line.points.first, let to = line.points.last else { continue }
            // The same line a second time (drawn twice for its look) would otherwise make a way there and back.
            let same = seen[line.points.count, default: []]
            if same.contains(where: { lines[$0].points == line.points }) { continue }
            seen[line.points.count] = same + [index]
            if let head = start, let tail = end {
                // The first line of a chain has no direction yet: it may be the one drawn backwards.
                let canTurnHead = chains[chains.count - 1].count == 1
                let ways = [(tail, from, false, false), (tail, to, false, true), (head, from, true, false),
                            (head, to, true, true)].prefix(canTurnHead ? 4 : 2)
                let apart = ways.map { $0.0.distance(to: $0.1) }
                // The nearest ends, and of equally near ones those that turn nothing round.
                if let best = apart.indices.min(by: { apart[$0] < apart[$1] }), apart[best] <= gap {
                    let (_, _, isHeadTurned, isTurned) = ways[best]
                    if isHeadTurned {
                        chains[chains.count - 1][0].isTurned = true
                        start = tail
                    }
                    chains[chains.count - 1].append(Part(line: index, isTurned: isTurned))
                    end = isTurned ? from : to
                    continue
                }
            }
            chains.append([Part(line: index)])
            (start, end) = (from, to)
        }
        return chains
    }

    private static func longest(_ chains: [[Part]], of lines: [RouteLine]) -> [Part] {
        guard chains.count > 1 else { return chains.first ?? [] }
        let lengths = chains.map { chain in
            chain.reduce(0.0) { sum, part in
                let points = lines[part.line].points
                return zip(points, points.dropFirst()).reduce(sum) { $0 + $1.0.distance(to: $1.1) }
            }
        }
        return chains[lengths.indices.max { lengths[$0] < lengths[$1] }!]
    }

    private static func sport(_ kind: String) -> Sport {
        let kind = kind.lowercased()
        let words: [(Sport, [String])] = [
            (.hiking, ["hik", "trek"]), (.running, ["run"]), (.cycling, ["cycl", "bik", "ride"]), (.walking, ["walk"]),
            (.mountaineering, ["mountaineer", "climb"]),
        ]
        return words.first { $0.1.contains { kind.contains($0) } }?.0 ?? .generic
    }
}

extension [Route.Point] {
    /// Some formats write 0 for a height nobody knows: a line of nothing but zeros has no heights.
    mutating func dropZeroHeights() {
        guard contains(where: { $0.height == 0 }), allSatisfy({ $0.height ?? 0 == 0 }) else { return }
        for index in indices { self[index].height = nil }
    }
}
