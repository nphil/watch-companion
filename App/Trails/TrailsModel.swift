import AppCore
import Diagnostics
import Foundation
import Observation
import Outland
import ScreenData
import Trails
import WatchLink

/// Finding trails: where is looked, what is there, and the one someone looks at.
@MainActor
@Observable
final class TrailsModel {
    enum Phase: Equatable {
        case idle, locating
        case searching(Double)
        case done
        case failed(AroundFailure)
    }

    /// Where the map should go. Each new one moves it, also to land it shows already.
    struct Goal: Equatable {
        let id = UUID()
        var land: TrailRegion
    }

    private(set) var phase = Phase.idle
    /// What was found, and of that what the filter leaves. The map shows them while the search goes on.
    private(set) var list = TrailList()
    private(set) var rows: [TrailList.Row] = []
    var filter = TrailFilter() {
        didSet {
            if filter.onlyLoops != oldValue.onlyLoops || filter.length != oldValue.length { findRounds() }
            filterRows()
            if filter != oldValue { measureAll() }
        }
    }
    /// How hard they may be, which only their heights tell. Nil: any.
    var grade: TrailGrade? {
        didSet {
            guard grade != oldValue else { return }
            filterRows()
            measureAll()
        }
    }
    /// Their heights are being fetched, because only some of them are wanted.
    private(set) var isMeasuring = false
    @ObservationIgnored private var measuring: Task<Void, Never>?
    @ObservationIgnored private var grades: [Trail: TrailGrade] = [:]
    /// Round trips over several trails, looked for once someone wants loops only. They stand among the loops.
    @ObservationIgnored private var rounds: [Trail] = []
    private(set) var isFindingRounds = false
    var onlyUnwalked = false { didSet { filterRows() } }
    /// The share of each trail found that activities went along, 0 to 1; one none came near is left out.
    private(set) var walkedShares: [String: Double] = [:]
    /// Those of which enough was walked to count.
    private(set) var walkedTrails: Set<String> = []
    /// The activities' lines the shares were found with, oldest first.
    @ObservationIgnored private var walks: [WaysPage.Walk] = []
    /// The land searched last.
    private(set) var searched: TrailRegion?
    /// The land the map shows.
    var seen: TrailRegion?
    private(set) var goal: Goal?
    /// Where this iPhone is, once someone asked for trails near it.
    private(set) var person: MapPlace?
    /// The heights of those that were on the screen, from a trail's start to its end.
    private(set) var profiles: [Trail: TrailProfile] = [:]
    /// The trail someone looks at.
    var visit: TrailVisit?
    /// The page of the route somebody draws is open. What was drawn stays when it closes.
    var isDrawing = false { didSet { if isDrawing { visit = nil } } }
    let drawing: RouteDrawing
    /// The place that was looked for by its name, while the land around it is the one searched.
    private(set) var place: String?
    /// The name that is looked for, until there is a place for it.
    private var sought: String?
    /// What the field says.
    var placeName: String? { place ?? sought }

    @ObservationIgnored private let source: any TrailSource & LoopSource
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private let spot: MapAround.Place
    /// A place by its name, best one near the land given, and what it is called. Nil when there is none.
    typealias Finder = @MainActor (String, TrailRegion?) async throws -> (place: MapPlace, name: String)?
    @ObservationIgnored private let find: Finder
    /// Never a name or a place.
    @ObservationIgnored private let note: (String, LogLevel) -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var foundAt: Date?

    /// Metres. Close in, still so much land: whole trails, not pieces. And no more at once: it takes long, and nobody
    /// finds a trail in it.
    private static let sides = 10_000.0...45_000
    /// The page opens with what it showed last, unless that was longer ago.
    private static let lasts = 1800.0

    init(source: any TrailSource & WaySource & LoopSource, spot: @escaping MapAround.Place, find: @escaping Finder,
         note: @escaping (String, LogLevel) -> Void) {
        (self.source, self.spot, self.find, self.note) = (source, spot, find, note)
        drawing = RouteDrawing(source: source, note: note)
        drawing.trails = { [weak self] in self?.list.rows.map(\.trail) ?? [] }
    }

    var isSearching: Bool {
        switch phase {
        case .locating, .searching: true
        case .idle, .done, .failed: false
        }
    }

    // MARK: Where to look

    /// What can be done with the land the map shows.
    enum Offer { case nothing, search, tooWide }

    var offer: Offer {
        // A phone's map is longer than wide: what counts is its middle.
        guard !isSearching, visit == nil, let middle = seen?.square else { return .nothing }
        if let searched, middle.share(in: searched) > 0.7 { return .nothing }
        return middle.size.across > Self.sides.upperBound ? .tooWide : .search
    }

    /// The page opened.
    func open() {
        guard task == nil else { return }
        if phase == .done, let searched, let foundAt, Date.now.timeIntervalSince(foundAt) < Self.lasts {
            goal = Goal(land: searched)
        } else {
            searchNearby()
        }
    }

    func searchNearby() {
        begin(.locating) {
            self.searched = nil
            let place = try await self.spot()
            try Task.checkCancellation()
            let person = MapPlace(latitude: place.latitude, longitude: place.longitude)
            self.person = person
            try await self.look(in: TrailRegion(around: person), movesMap: true)
        }
    }

    /// The land the map shows.
    func searchHere() {
        guard let seen else { return }
        begin(.searching(0)) { try await self.look(in: seen.fit(Self.sides), movesMap: false) }
    }

    /// The same once more, after a failure.
    func searchAgain() {
        if let sought { return search(for: sought) }
        guard let searched else { return searchNearby() }
        let place = place
        begin(.searching(0)) { try await self.look(in: searched, movesMap: false) }
        self.place = place
    }

    func search(around place: MapPlace, called name: String) {
        begin(.searching(0)) { try await self.look(in: TrailRegion(around: place), movesMap: true) }
        self.place = name
    }

    /// What somebody says they want to walk: how long, what kind, how hard and where. Words that ask for none of it are
    /// the name of a place. `at` is that place where it was picked from a list.
    func plan(_ text: String, isImperial: Bool, at chosen: (place: MapPlace, name: String)? = nil) {
        let wish = TrailWish(text, isImperial: isImperial)
        (visit, isDrawing) = (nil, false)
        if let wish {
            filter = TrailFilter(wish)
            (onlyUnwalked, grade) = (wish.onlyUnwalked, wish.grade)
        }
        if let chosen { return search(around: chosen.place, called: chosen.name) }
        switch wish?.place ?? .named(text) {
        case .named(let name): search(for: name)
        case .nearby: searchNearby()
        // The list there is only gets shorter.
        case .shown where phase == .done && offer == .nothing: break
        case .shown: seen == nil ? searchNearby() : searchHere()
        }
    }

    private func search(for name: String) {
        let near = seen
        begin(.locating) {
            guard let found = try await self.find(name, near) else { throw AroundFailure.unknownPlace }
            try Task.checkCancellation()
            (self.place, self.sought) = (found.name, nil)
            try await self.look(in: TrailRegion(around: found.place), movesMap: true)
        }
        sought = name
    }

    /// What was found so far stays.
    func stop() {
        guard isSearching else { return }
        end()
        phase = list.rows.isEmpty ? .idle : .done
    }

    // MARK: One of them

    func look(at trail: Trail) {
        guard visit?.trail != trail else { return }
        let visit = TrailVisit(trail, profiles[trail])
        self.visit = visit
        Task { await visit.load(from: source) }
    }

    /// The line and the heights of the one looked at, after they could not be had.
    func loadAgain() async { await visit?.load(from: source) }

    /// The heights of one on the screen. Left out when they cannot be had: the row then says less.
    func measure(_ trail: Trail) async {
        guard profiles[trail] == nil, let profile = try? await source.profile(of: trail) else { return }
        profiles[trail] = profile
        grades[trail] = usual(trail)?.grade
    }

    /// Some that could fit are left out, because their heights could not be had.
    var lacksHeights: Bool {
        grade != nil && !isMeasuring && (list.rows(filter).map(\.trail) + rounds).contains { profiles[$0] == nil }
    }

    /// The heights of all that the other filters leave, the nearest first.
    func measureAll() {
        measuring?.cancel()
        (measuring, isMeasuring) = (nil, false)
        guard grade != nil, phase == .done else { return }
        var left = (list.rows(filter).map(\.trail) + rounds).filter { profiles[$0] == nil }[...]
        guard !left.isEmpty else { return }
        isMeasuring = true
        measuring = Task {
            await withTaskGroup(of: Void.self) { group in
                for trail in left.prefix(4) { group.addTask { await self.measure(trail) } }
                left = left.dropFirst(4)
                while await group.next() != nil, !Task.isCancelled {
                    filterRows()
                    if let trail = left.popFirst() { group.addTask { await self.measure(trail) } }
                }
            }
            if !Task.isCancelled { isMeasuring = false }
        }
    }

    /// What it takes, the way people walk it.
    func usual(_ trail: Trail) -> TrailProfile? {
        profiles[trail].map { trail.usualWalk($0).profile($0) }
    }

    // MARK: Round trips

    /// Around the person, else around the middle of the land searched, and where the nearest trails farther away begin: a
    /// round trip is looked for within 5 km of a place.
    private func findRounds() {
        finding?.cancel()
        (finding, isFindingRounds, rounds) = (nil, false, [])
        guard filter.onlyLoops, phase == .done, let searched else { return }
        isFindingRounds = true
        let origin = person.flatMap { searched.contains($0) ? $0 : nil } ?? searched.middle, known = list
        // Longer than a day's walk the finder does not go, and round the block is no trip.
        let wanted = (filter.length ?? 3000..<20_000).clamped(to: 1500..<25_000)
        finding = Task {
            for place in Self.places(from: origin, known) where !wanted.isEmpty {
                var here: [Trail] = []
                do {
                    for try await loops in source.loops(near: place, metres: wanted.lowerBound...wanted.upperBound) {
                        here = loops.filter { !known.has($0) }.map { $0.trail(called: "Loop") }
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    note("Loops: \(AroundFailure(error).reason)", .problem)
                }
                guard !Task.isCancelled else { return }
                // All of one place at once: they join the list by how near they are, and it should not jump all the time.
                rounds += here.filter { new in !rounds.contains { $0.id == new.id } }
                filterRows()
                measureAll()
            }
            isFindingRounds = false
            await match(walks)
        }
    }

    private static func places(from origin: MapPlace, _ list: TrailList) -> [MapPlace] {
        var places = [origin]
        for row in list.rows where places.count < 3 && !places.contains(where: { [$0].distance(from: row.trail.start) < 7000 }) {
            places.append(row.trail.start)
        }
        return places
    }

    // MARK: Walked

    /// Once a search is done: off the main thread, so that the list never waits for it.
    func match(_ walks: [WaysPage.Walk]) async {
        let run = run, shares = await Self.shares(walks, among: list.rows.map(\.trail) + rounds)
        guard run == self.run else { return }
        (self.walks, walkedShares) = (walks, shares)
        walkedTrails = Set(shares.filter { $0.value >= WalkedShare.whole }.keys)
        filterRows()
    }

    func isWalked(_ trail: Trail) -> Bool { walkedTrails.contains(trail.id) }

    /// Whether "Not walked" would leave some and hide some.
    var hasBothKinds: Bool {
        list.rows.contains { isWalked($0.trail) } && !list.rows.allSatisfy { isWalked($0.trail) }
    }

    /// The newest activity that went along a good part of it, or else any of it.
    func lastWalk(of trail: Trail) async -> ActivityRow? { await Self.last(walks, along: trail) }

    @concurrent
    private static func shares(_ walks: [WaysPage.Walk], among trails: [Trail]) async -> [String: Double] {
        walked(walks.map { $0.line.map(\.onMap) }, among: trails)
    }

    @concurrent
    private static func last(_ walks: [WaysPage.Walk], along trail: Trail) async -> ActivityRow? {
        var some: ActivityRow?
        for walk in walks.reversed() {
            guard let share = walked([walk.line.map(\.onMap)], among: [trail])[trail.id] else { continue }
            if share >= WalkedShare.partly { return walk.row }
            some = some ?? walk.row
        }
        return some
    }

    // MARK: Inside

    private func filterRows() {
        rows = list.rows(filter)
        if !rounds.isEmpty { rows = TrailList(rows.map(\.trail) + rounds, near: searched, person: person).rows }
        if onlyUnwalked { rows.removeAll { isWalked($0.trail) } }
        if let grade { rows.removeAll { grades[$0.trail] != grade } }
    }

    private func begin(_ phase: Phase, _ work: @escaping () async throws -> Void) {
        end()
        let run = run
        (visit, place, sought) = (nil, nil, nil)
        self.phase = phase
        task = Task {
            var failure: AroundFailure?
            do { try await work() } catch { failure = AroundFailure(error) }
            guard run == self.run else { return }
            task = nil
            if let failure {
                self.phase = .failed(failure)
                note("Trails: \(failure.reason)", .problem)
            }
        }
    }

    private func end() {
        finding?.cancel()
        measuring?.cancel()
        (rounds, isFindingRounds, isMeasuring) = ([], false, false)
        run += 1
        task?.cancel()
        task = nil
    }

    private func look(in land: TrailRegion, movesMap: Bool) async throws {
        searched = land
        if movesMap { goal = Goal(land: land) }
        phase = .searching(0)
        let began = ContinuousClock.now
        for try await step in source.trails(in: land) {
            try Task.checkCancellation()
            show(step.trails)
            phase = .searching(step.share)
        }
        try Task.checkCancellation()
        (phase, foundAt) = (.done, .now)
        findRounds()
        measureAll()
        drawing.nameAgain()
        let took = began.duration(to: .now).components
        note("Trails: \(list.rows.count) found in \(took.seconds) s", .normal)
    }

    private func show(_ trails: [Trail]) {
        list = TrailList(trails, near: searched, person: person)
        filterRows()
    }
}

extension TrailFilter {
    fileprivate init(_ wish: TrailWish) {
        self.init()
        (length, onlyLoops, withTracks) = (wish.length, wish.onlyLoops, wish.withTracks)
    }
}

extension TrailList {
    /// A round trip over one trail that is a loop by itself is that trail.
    fileprivate func has(_ loop: Loop) -> Bool {
        loop.trails.count == 1 && rows.contains { $0.trail.isLoop && $0.trail.name == loop.trails[0] }
    }
}

extension Place {
    fileprivate var onMap: MapPlace { MapPlace(latitude: latitude, longitude: longitude) }
}

/// The trail someone looks at, which way they would walk it, and where their finger is on it.
@MainActor
@Observable
final class TrailVisit {
    let trail: Trail
    /// Changing it changes the figures, the heights and the line that is saved.
    var walk = TrailWalk() { didSet { if walk != oldValue { reshape() } } }
    /// Nil until its heights are there.
    private(set) var shape: RouteShape?
    private(set) var failure: AroundFailure?
    /// Metres from the start to the finger.
    var held: Double?

    @ObservationIgnored private var route: Route?

    init(_ trail: Trail, _ profile: TrailProfile?) {
        self.trail = trail
        walk = trail.usualWalk(profile)
    }

    /// What is saved: the whole line, the way it is walked.
    var walked: Route? { route.map(walk.route) }
    var key: String { walk.key(trail) }
    /// How long the way is, as far as it is known.
    var metres: Double { shape?.metres ?? trail.metres * (walk.isBothWays ? 2 : 1) }
    /// Where the finger is on the ground.
    var spot: MapPlace? { held.flatMap { shape?.place(at: $0) } }

    func load(from source: any TrailSource) async {
        failure = nil
        do {
            let profile = try await source.profile(of: trail), route = try await source.route(of: trail)
            // Which end is the lower one is only known now; nobody has turned it round meanwhile.
            if self.route == nil, walk == trail.usualWalk(nil) { walk = trail.usualWalk(profile) }
            self.route = route
            reshape()
        } catch {
            failure = AroundFailure(error)
        }
    }

    private func reshape() {
        held = nil
        guard let walked else { return }
        Task {
            let walk = walk, shape = await Self.shape(of: walked)
            if walk == self.walk { self.shape = shape }
        }
    }

    @concurrent
    private static func shape(of route: Route) async -> RouteShape { RouteShape(route) }
}

/// Every visit is one of its own, also to the same trail.
extension TrailVisit: Hashable {
    nonisolated static func == (one: TrailVisit, other: TrailVisit) -> Bool { one === other }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
