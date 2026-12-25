import Foundation
import Outland

/// All pieces of the open map that carry one name, joined where they meet: branches between the places where the trail
/// ends or forks. Lengths are in units of the closest zoom level, about 2 m.
struct TrailNet {
    private struct Branch {
        var from: Int, to: Int
        var line: [Point]
        var length: Double
        /// Its length as far as somebody likes to walk there.
        var cost: Double

        init(from: Int, to: Int, line: [Point], by dislike: Double = 1) {
            (self.from, self.to, self.line, length) = (from, to, line, line.length)
            cost = length * dislike
        }

        func other(_ place: Int) -> Int { place == from ? to : from }
        func line(from place: Int) -> [Point] { place == from ? line : line.reversed() }
    }

    /// One line to walk, for each part of the net that hangs together.
    struct Walk {
        var line: [Point]
        var isLoop: Bool
        /// Nothing but a ring: it can begin anywhere.
        var isRing: Bool
        /// Where any branch of that part ends, on the line or not.
        var ends: [Point]
    }

    /// Ends this close to each other or to a line meet there: a pixel of a tile is half a unit, and the tiles leave out
    /// points, and with them many a fork.
    private static let meet = 2.0
    /// Ends this close to each other, about 60 m, are the two sides of a road: the trail goes on there.
    private static let across = 30.0

    private var branches: [Branch] = []
    private var places: [Point] = []
    /// The branches at each place, one that comes back to it twice.
    private var doors: [[Int]] = []
    /// Places that stay one although nothing forks there.
    private var marks: Set<Int> = []

    /// The pieces of one trail.
    init(_ lines: [[Point]]) {
        self.init(pieces: lines.map { ($0, 1) }, marks: [])
        let steps = gaps(upTo: Self.across, loops: 0.07).map { Branch(from: $0.from, to: $0.to, line: [places[$0.from], places[$0.to]]) }
        if !steps.isEmpty { connect(branches + steps) }
    }

    /// All ways of a piece of land, each with how little one likes to walk there (1: gladly), to find the way between `marks`.
    init(pieces lines: [(line: [Point], dislike: Double)], marks: [Point]) {
        var index: [SIMD2<Int32>: [Int]] = [:], pieces: [Branch] = [], known: [SIMD2<Int32>: [Int]] = [:]
        func place(_ point: Point) -> Int {
            let cell = Self.cell(point, Self.meet)
            for x in -1...1 as ClosedRange<Int32> {
                for y in -1...1 as ClosedRange<Int32> {
                    if let near = index[cell &+ SIMD2(x, y)]?.first(where: { (places[$0] - point).length < Self.meet }) { return near }
                }
            }
            places.append(point)
            index[cell, default: []].append(places.count - 1)
            return places.count - 1
        }
        for (line, dislike) in Self.split(lines.filter { $0.line.count > 1 }, marks) {
            let piece = Branch(from: place(line[0]), to: place(line[line.count - 1]), line: line, by: dislike)
            guard piece.from != piece.to || piece.length > 8 * Self.meet else { continue }
            // Some ways are on the map twice.
            let pair = SIMD2(Int32(min(piece.from, piece.to)), Int32(max(piece.from, piece.to)))
            let isKnown = known[pair, default: []].contains { at in
                abs(pieces[at].length - piece.length) < 0.02 * piece.length + Self.meet
                    && (pieces[at].line.halfway - piece.line.halfway).length < 2 * Self.meet
            }
            guard !isKnown else { continue }
            known[pair, default: []].append(pieces.count)
            pieces.append(piece)
        }
        self.marks = Set(marks.map(place))
        connect(pieces)
    }

    /// The gaps between its parts, and between the two ends of what is nearly a loop, that some other way may close.
    func gaps() -> [(from: Point, to: Point)] {
        gaps(upTo: 600, loops: 0.12).filter { (places[$0.from] - places[$0.to]).length > Self.across }.map { (places[$0.from], places[$0.to]) }
    }

    /// The way between the first two marks that one would take. Nil when there is none.
    func way(_ from: Point, _ to: Point) -> [Point]? {
        func mark(_ point: Point) -> Int? { marks.first { (places[$0] - point).length < Self.meet } }
        guard let start = mark(from), let end = mark(to), start != end else { return nil }
        let steps = steps(to: end, ways(from: [start], over: Set(branches.indices), until: end))
        return steps.isEmpty ? nil : line(steps)
    }

    /// The ends to be joined so that parts become one and a way that nearly closes does, the nearest first. `loops`: the
    /// share of its length that a way may lack to be a loop.
    private func gaps(upTo far: Double, loops: Double) -> [(from: Int, to: Int)] {
        var part = [Int](places.indices), size = [Double](repeating: 0, count: places.count)
        func root(_ place: Int) -> Int {
            var place = place
            while part[place] != place { place = part[place] }
            return place
        }
        for branch in branches {
            let (one, other) = (root(branch.from), root(branch.to))
            if one != other {
                part[other] = one
                size[one] += size[other]
            }
            size[one] += branch.length
        }
        let ends = places.indices.filter { doors[$0].count == 1 }
        var pairs: [(far: Double, from: Int, to: Int)] = []
        for (index, from) in ends.enumerated() {
            for to in ends[(index + 1)...] {
                let gap = places[to] - places[from]
                if abs(gap.x) <= far, abs(gap.y) <= far, gap.length <= far { pairs.append((gap.length, from, to)) }
            }
        }
        var taken: Set<Int> = [], gaps: [(from: Int, to: Int)] = []
        for pair in pairs.sorted(by: { ($0.far, $0.from, $0.to) < ($1.far, $1.from, $1.to) }) where taken.isDisjoint(with: [pair.from, pair.to]) {
            let (one, other) = (root(pair.from), root(pair.to))
            // Both ends of a short piece are near to each other without meaning anything.
            guard one != other || pair.far < loops * size[one] else { continue }
            taken.formUnion([pair.from, pair.to])
            gaps.append((pair.from, pair.to))
            if one != other {
                part[other] = one
                size[one] += size[other]
            }
        }
        return gaps
    }

    private static func cell(_ point: Point, _ side: Double) -> SIMD2<Int32> {
        let cell = (point / side).rounded(.down)
        return SIMD2(Int32(cell.x), Int32(cell.y))
    }

    /// Cuts the lines where another one ends on them, and at the marks.
    private static func split(_ lines: [(line: [Point], dislike: Double)], _ marks: [Point]) -> [(line: [Point], dislike: Double)] {
        let side = 32.0
        var ends: [SIMD2<Int32>: [Point]] = [:]
        for end in marks + lines.flatMap({ [$0.line[0], $0.line[$0.line.count - 1]] }) { ends[cell(end, side), default: []].append(end) }
        return lines.flatMap { line, dislike -> [(line: [Point], dislike: Double)] in
            var parts: [[Point]] = [], part = [line[0]]
            let last = line[line.count - 1]
            for (from, to) in zip(line, line.dropFirst()) {
                let along = to - from, square = (along * along).sum()
                guard square > 0 else { continue }
                var cuts: [Double] = []
                let low = cell(pointwiseMin(from, to) - meet, side), high = cell(pointwiseMax(from, to) + meet, side)
                for x in low.x...high.x {
                    for y in low.y...high.y {
                        for end in ends[SIMD2(x, y)] ?? [] {
                            let share = min(max(((end - from) * along).sum() / square, 0), 1), at = from + along * share
                            if (end - at).length < meet, (at - line[0]).length > meet, (at - last).length > meet { cuts.append(share) }
                        }
                    }
                }
                for share in cuts.sorted() {
                    part.append(from + along * share)
                    parts.append(part)
                    part = [from + along * share]
                }
                part.append(to)
            }
            return (parts + [part]).filter { $0.count > 1 && $0.length > 0 }.map { ($0, dislike) }
        }
    }

    /// Makes one branch of all pieces between two forks or ends.
    private mutating func connect(_ pieces: [Branch]) {
        branches = []
        var at = [[Int]](repeating: [], count: places.count), isDone = [Bool](repeating: false, count: pieces.count)
        for (index, piece) in pieces.enumerated() {
            at[piece.from].append(index)
            at[piece.to].append(index)
        }
        func isPassed(_ place: Int) -> Bool { at[place].count == 2 && !marks.contains(place) }
        func follow(_ first: Int, from start: Int) {
            var line = pieces[first].line(from: start), place = pieces[first].other(start), piece = first, cost = pieces[first].cost
            isDone[first] = true
            while place != start, isPassed(place), let next = at[place].first(where: { $0 != piece }), !isDone[next] {
                line += pieces[next].line(from: place).dropFirst()
                (place, piece) = (pieces[next].other(place), next)
                cost += pieces[next].cost
                isDone[next] = true
            }
            var branch = Branch(from: start, to: place, line: line)
            branch.cost = cost
            branches.append(branch)
        }
        for place in places.indices where !isPassed(place) {
            for piece in at[place] where !isDone[piece] { follow(piece, from: place) }
        }
        // What is left are rings without a fork.
        for piece in pieces.indices where !isDone[piece] { follow(piece, from: pieces[piece].from) }
        doors = [[Int]](repeating: [], count: places.count)
        for (index, branch) in branches.enumerated() {
            doors[branch.from].append(index)
            doors[branch.to].append(index)
        }
    }

    // MARK: One line to walk

    /// `likesLoops`: its name says that it goes around.
    func walks(likesLoops: Bool) -> [Walk] {
        var isSeen = [Bool](repeating: false, count: branches.count), walks: [Walk] = []
        for first in branches.indices where !isSeen[first] {
            var own = [first], next = 0
            isSeen[first] = true
            while next < own.count {
                for place in [branches[own[next]].from, branches[own[next]].to] {
                    for branch in doors[place] where !isSeen[branch] {
                        isSeen[branch] = true
                        own.append(branch)
                    }
                }
                next += 1
            }
            let ends = Set(own.flatMap { [branches[$0].from, branches[$0].to] }).filter { doors[$0].count == 1 }.sorted()
            var walk = walk(own, likesLoops)
            // Its two ends only meet within a few metres.
            if walk.isLoop { walk.line[walk.line.count - 1] = walk.line[0] }
            // The pieces come in any order; the line is always the same.
            if walk.isLoop ? walk.line.isTurningLeft : walk.line[walk.line.count - 1].x < walk.line[0].x { walk.line.reverse() }
            walks.append(Walk(line: walk.line, isLoop: walk.isLoop, isRing: walk.isLoop && ends.isEmpty, ends: ends.map { places[$0] }))
        }
        return walks
    }

    private typealias Step = (branch: Int, from: Int)

    private func walk(_ own: [Int], _ likesLoops: Bool) -> (line: [Point], isLoop: Bool) {
        if own.count == 1 { return (branches[own[0]].line, branches[own[0]].from == branches[own[0]].to) }
        let through = longest(own)
        guard let ring = ring(own) else { return (line(through), false) }
        // Out to the ring, around and back the same way: that is how one walks a trail that is mostly a ring. When it goes
        // on at two sides of the ring, it is a way through.
        let around = length(ring), (stem, second) = stems(own, around: ring)
        let isRing = around >= length(through) * (likesLoops ? 0.25 : 0.5) && second < around * (likesLoops ? 0.5 : 0.15)
        guard isRing else { return (line(through), false) }
        let start = stem.first.map(\.from), at = start.flatMap { place in ring.firstIndex { $0.from == place } } ?? 0
        let way = Array(ring[at...] + ring[..<at])
        let back = stem.reversed().map { Step($0.branch, branches[$0.branch].other($0.from)) }
        return (line(back + way + stem), true)
    }

    private func length(_ steps: [Step]) -> Double { steps.reduce(0) { $0 + branches[$1.branch].length } }

    private func line(_ steps: [Step]) -> [Point] {
        steps.reduce(into: []) { line, step in line += branches[step.branch].line(from: step.from).dropFirst(line.isEmpty ? 0 : 1) }
    }

    /// The best ways from some places to all others over these branches, or as far as one of them: how far each is, and the
    /// step that leads there.
    private func ways(from starts: some Sequence<Int>, over own: Set<Int>, until goal: Int? = nil) -> [Int: (far: Double, step: Step?)] {
        var known: [Int: (far: Double, step: Step?)] = [:], open: [Int: (far: Double, step: Step?)] = [:]
        for start in starts { open[start] = (0, nil) }
        while let (place, best) = open.min(by: { ($0.value.far, $0.key) < ($1.value.far, $1.key) }) {
            open[place] = nil
            known[place] = best
            if place == goal { break }
            for branch in doors[place] where own.contains(branch) {
                let next = branches[branch].other(place), far = best.far + branches[branch].cost
                if known[next] == nil, far < open[next]?.far ?? .infinity { open[next] = (far, Step(branch, place)) }
            }
        }
        return known
    }

    private func steps(to place: Int, _ ways: [Int: (far: Double, step: Step?)]) -> [Step] {
        var steps: [Step] = [], at = place
        while let step = ways[at]?.step {
            steps.append(step)
            at = step.from
        }
        return steps.reversed()
    }

    /// From end to end without a detour, between the two places farthest from each other.
    private func longest(_ own: [Int]) -> [Step] {
        let all = Set(own), places = Set(own.flatMap { [branches[$0].from, branches[$0].to] }).sorted()
        let ends = places.filter { doors[$0].count == 1 }
        var best: (far: Double, to: Int, ways: [Int: (far: Double, step: Step?)])?
        // A net of streets with one name has hundreds of forks: some of them will do.
        for start in (ends.count > 1 ? ends : places).prefix(60) {
            let ways = ways(from: [start], over: all)
            if let (to, way) = ways.max(by: { ($0.value.far, $0.key) < ($1.value.far, $1.key) }), way.far > best?.far ?? -1 {
                best = (way.far, to, ways)
            }
        }
        return best.map { steps(to: $0.to, $0.ways) } ?? []
    }

    /// The longest way around that passes no place twice. Nil when there is none, or too many to try.
    private func ring(_ own: [Int]) -> [Step]? {
        var core = Set(own), degree: [Int: Int] = [:]
        for branch in own { for place in [branches[branch].from, branches[branch].to] { degree[place, default: 0] += 1 } }
        var ends = degree.filter { $0.value == 1 }.map(\.key)
        while let end = ends.popLast() {
            guard let branch = doors[end].first(where: core.contains) else { continue }
            core.remove(branch)
            let other = branches[branch].other(end)
            degree[other]! -= 1
            if degree[other] == 1 { ends.append(other) }
        }
        guard !core.isEmpty, core.count <= 60 else { return nil }
        var best: (length: Double, steps: [Step])?, tries = 0
        func go(_ start: Int, _ place: Int, _ steps: [Step], _ far: Double, _ passed: Set<Int>) {
            tries += 1
            for branch in doors[place].sorted() where core.contains(branch) && steps.last?.branch != branch && tries < 20_000 {
                let next = branches[branch].other(place), length = far + branches[branch].length
                if next == start {
                    if steps.first?.branch != branch, length > best?.length ?? 0 { best = (length, steps + [Step(branch, place)]) }
                } else if next > start, !passed.contains(next) {
                    go(start, next, steps + [Step(branch, place)], length, passed.union([next]))
                }
            }
        }
        for start in Set(core.flatMap { [branches[$0].from, branches[$0].to] }).sorted() { go(start, start, [], 0, []) }
        return best?.steps
    }

    /// The longest way off a ring, and how long the longest one is that leaves it elsewhere.
    private func stems(_ own: [Int], around ring: [Step]) -> (longest: [Step], second: Double) {
        let ways = ways(from: ring.map(\.from), over: Set(own).subtracting(ring.map(\.branch)))
        guard let far = ways.max(by: { ($0.value.far, $0.key) < ($1.value.far, $1.key) }), far.value.far > 0 else { return ([], 0) }
        let stem = steps(to: far.key, ways), start = stem.first?.from
        let others = ways.keys.filter { steps(to: $0, ways).first?.from != start }
        return (stem, others.compactMap { ways[$0]?.far }.max() ?? 0)
    }
}

extension [Point] {
    /// Around against the clock, as the map shows it.
    fileprivate var isTurningLeft: Bool { zip(self, dropFirst()).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } < 0 }

    /// The point in the middle of a line, by its length.
    fileprivate var halfway: Point {
        var left = length / 2
        for (from, to) in zip(self, dropFirst()) {
            let step = (to - from).length
            if step >= left, step > 0 { return from + (to - from) * (left / step) }
            left -= step
        }
        return self[0]
    }
}
