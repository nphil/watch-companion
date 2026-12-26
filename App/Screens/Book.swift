import AppCore
import AppSources
import Faces
import Foundation
import HomeLink
import Observation
import ScreenData
import Trails
import WatchStore

/// What every page reads from: the chosen watch, or made-up data while someone looks around without one.
@MainActor
@Observable
final class Book {
    static let shared = Book()

    /// The watch and Home Assistant as pages show them.
    struct Watch {
        var name: String
        var battery: Int?
        var software: String?
        var isConnected: Bool
        /// The first connection of this start is still being made.
        var isConnecting: Bool
        var isSyncing: Bool
        var ringingUntil: Date?
        var home: HomeState
        var kinds: Set<DataKind>
    }

    /// How asking the watch for what is new went.
    enum SyncResult {
        case done, away
        /// It takes longer and goes on by itself.
        case underWay

        /// The short answer to pulling a page down.
        var words: String? {
            switch self {
            case .done: "Up to date"
            case .away: "Watch not connected"
            case .underWay: nil
            }
        }
    }

    /// Where data comes from and which edition of it: the cue to read again.
    struct Edition: Equatable {
        var isSample: Bool
        var version: Int
    }

    private let link = LinkModel.shared
    private let home = HomeModel.shared
    private(set) var sample: SampleWatch?
    private var sampleVersion = 0
    private var sampleSettings = SampleSettings()
    private var sampleHasCalendar = false
    private var sampleApps: AppsModel?
    private var sampleRoutes: ShelfModel<SavedRoute>?
    private var sampleMapRoutes: MapRoutes?
    private var sampleTrails: TrailsModel?
    private var sampleWorkouts: ShelfModel<SavedWorkout>?
    private var sampleFaces: FacesModel?
    private var sampleNotices: NoticesModel?
    @ObservationIgnored private var preparing: (state: SampleWatch.State, day: Int?, watch: Task<SampleWatch?, Never>)?
    @ObservationIgnored private var pages: (watch: UUID?, pages: Pages)?

    let words = Words()

    var isSample: Bool { sample != nil }
    var apps: AppsModel { sampleApps ?? link.apps }
    var takesApps: Bool { isSample || link.kind.appFile != nil }
    var routes: ShelfModel<SavedRoute> { sampleRoutes ?? link.routes }
    /// What the watch calls its own list of routes. Nil for one that takes none.
    var routeList: String? { (isSample ? WatchKind.all.lazy.compactMap(\.routes).first : link.kind.routes)?.list }
    /// The routes on Outland's map.
    var mapRoutes: MapRoutes { sampleMapRoutes ?? link.mapRoutes }
    var trails: TrailsModel { sampleTrails ?? link.trails }
    /// Where the weather on a trail comes from.
    var forecasts: any ForecastSource {
        guard isSample else { return weather }
        let date = date
        return SampleWeather(now: { date })
    }
    private let weather = USWeather(keeping: .cachesDirectory.appending(path: "weather", directoryHint: .isDirectory),
                                    fetch: WeatherWeb.fetch)
    /// The clock and the colours are being chosen, over Today.
    var isChoosingLook = false
    /// The trail finder is open, over the place in front.
    var isFindingTrails = false

    func findTrails() { isFindingTrails = true }

    /// The same, looking for what somebody said they want to walk.
    func planHike(_ words: String) {
        trails.plan(words, isImperial: self.words.isImperial)
        isFindingTrails = true
    }

    /// What somebody said they want to train, for the page Workouts to read.
    var workoutWords = ""

    func planWorkout(_ words: String) {
        workoutWords = words
        workouts.request = .list
    }

    /// What somebody said a watch face should be like, for the page Faces to read.
    var faceWords = ""
    /// That page is asked for.
    var isAskedForFaces = false

    func makeFace(_ words: String) {
        faceWords = words
        isAskedForFaces = true
    }

    /// The same, ready for a route somebody draws.
    func drawRoute() {
        trails.drawing.open(beside: routes)
        trails.isDrawing = true
        isFindingTrails = true
    }

    var workouts: ShelfModel<SavedWorkout> { sampleWorkouts ?? link.workouts }
    var takesWorkouts: Bool { isSample || link.kind.workouts != nil }
    var faces: FacesModel { sampleFaces ?? link.faces }
    var notices: NoticesModel { sampleNotices ?? link.notices }
    /// The watch's settings page with calls and texts. Nil where the watch's switch for apps is not known.
    var noticeSettings: Int? { link.kind.appNotices?.around }
    /// The watch's half of the faces: on the watch, or offered by a source.
    var faceApp: ListedApp? { apps.app(for: AppsModel.faces) }
    /// How to pick the app's watch face on the watch, once.
    var faceHint: String? { faceApp.map { link.kind.faceHint($0.name) } }
    /// Only for a watch that shows them, or can get what shows them.
    var takesFaces: Bool { takesApps && (faceApp?.button != nil || faceApp?.onWatch != nil || faces.status.asked != nil) }
    var edition: Edition { Edition(isSample: isSample, version: isSample ? sampleVersion : heldVersion ?? link.dataVersion) }
    /// In the background the watch goes on sending, but no page reads or draws what nobody sees: the edition stands still.
    var isInFront = true {
        didSet { if isInFront != oldValue { heldVersion = isInFront ? nil : link.dataVersion } }
    }
    private var heldVersion: Int?

    /// Now, on the watch's clock.
    var now: Double {
        sample?.now ?? Clock.minute(Int(Date.now.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT())
    }
    var today: Int { Clock.day(of: now) }
    /// Now, or then in the made-up day.
    var date: Date { sample.map { Date(timeIntervalSince1970: $0.now * 60 - Double(TimeZone.current.secondsFromGMT())) } ?? .now }

    var watch: Watch {
        if let state = sample?.state {
            return Watch(
                name: link.kind.entries[0].name, battery: 49, software: "11.09", isConnected: state != .away,
                isConnecting: false, isSyncing: state == .syncing && sampleVersion == 0, ringingUntil: sampleRingsUntil,
                home: state == .nohome ? .unreachable(since: Date(timeIntervalSince1970: (now - 451) * 60))
                    : .connected(lastAnswer: Date(timeIntervalSince1970: (now - 2) * 60)),
                kinds: sampleKinds)
        }
        return Watch(
            name: link.name ?? link.kind.entries[0].name, battery: link.battery, software: link.software,
            isConnected: link.phase == .ready,
            isConnecting: [.connecting, .opening, .introducing].contains(link.phase) && !wasConnected,
            isSyncing: link.fetching != nil, ringingUntil: link.ringingUntil, home: home.state, kinds: home.kinds)
    }

    private var sampleRingsUntil: Date?
    private var sampleKinds = Set(DataKind.allCases)
    /// A watch that was there once and went is away; before that it is only not there yet.
    private(set) var wasConnected = false
    func noteConnection() { if link.phase == .ready { wasConnected = true } }

    // MARK: Reading

    /// Reads away from the main thread. Nil without data.
    func read<Value: Sendable>(_ body: @escaping @Sendable (Pages) throws -> Value) async -> Value? {
        if let sample { return await Self.run(sample.pages, body) }
        if pages == nil || pages?.watch != link.watchID {
            let offset = TimeZone.current.secondsFromGMT()
            pages = await link.read { Pages(store: $0, phoneOffset: offset) }.map { (link.watchID, $0) }
        }
        guard let pages = pages?.pages else { return nil }
        return await Self.run(pages, body)
    }

    /// Changes what is stored; every page reads again.
    func write(_ body: @escaping @Sendable (Pages) throws -> Void) async {
        _ = await read(body)
        // A store of a watch says so itself; the made-up one has nobody listening.
        if sample != nil { sampleVersion += 1 }
    }

    @concurrent
    private static func run<Value: Sendable>(_ pages: Pages, _ body: @Sendable (Pages) throws -> Value) async -> Value? {
        try? body(pages)
    }

    // MARK: Made-up data

    /// Shows a made-up day. Without `day` it is today's.
    func lookAround(_ state: SampleWatch.State = .normal, day: Int? = nil) async {
        prepareSample(state, day: day)
        let made = await preparing?.watch.value
        let held = Show.asked.page == "app" ? Show.asked.value.map { $0 / 100 } : nil
        if let made {
            let apps = await SampleApps.model(state, held: held)
            let share = Show.asked.page == "route" ? Show.asked.value.map { $0 / 100 } : nil
            let routes = await SampleRoutes.model(made, state, held: share)
            let mapRoutes = MapRoutes(apps: apps, library: routes)
            if ["routes", "routemap"].contains(Show.asked.page), let first = routes.items?.first {
                mapRoutes.add(first.id, isWatchThere: true)
            }
            (sampleApps, sampleRoutes, sampleMapRoutes) = (apps, routes, mapRoutes)
            let tiles = URL.temporaryDirectory.appending(path: "trails", directoryHint: .isDirectory)
            let source: any TrailSource & WaySource & LoopSource =
                Show.asked.hasRealMap ? TrailFinder(keeping: tiles) : SampleTrails()
            sampleTrails = TrailsModel(source: source, spot: {
                if Show.asked.page == "trailsrefused" { throw AroundFailure.notAllowed }
                return (SampleTrails.place.latitude, SampleTrails.place.longitude)
            }, find: { name, _ in (SampleTrails.place, name) }) { _, _ in }
            let workoutShare = Show.asked.page == "workout" ? Show.asked.value.map { $0 / 100 } : nil
            sampleWorkouts = await SampleWorkouts.model(state, held: workoutShare)
            let faces = SampleFaces.model(state, apps: sampleApps)
            faces.follow(is12Hour: words.hasHalves, hasCalendar: sampleHasCalendar)
            sampleFaces = faces
            sampleNotices = SampleNotices.model(state, now: Date(timeIntervalSince1970: made.now * 60 - Double(TimeZone.current.secondsFromGMT())))
        }
        sample = made
        preparing = nil
        sampleSettings = SampleSettings()
    }

    /// Makes the made-up watch ahead of time, so that looking around opens at once.
    func prepareSample(_ state: SampleWatch.State = .normal, day: Int? = nil) {
        let day = day ?? Clock.day(of: Clock.minute(Int(Date.now.timeIntervalSince1970),
                                                    offset: TimeZone.current.secondsFromGMT()))
        guard sample == nil, preparing?.state != state || preparing?.day != day else { return }
        preparing = (state, day, Task(priority: .utility) { await Self.make(state, day: day) })
    }

    @concurrent
    private static func make(_ state: SampleWatch.State, day: Int) async -> SampleWatch? {
        let program = Bundle.main.executableURL
        let built = try? program?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return try? SampleWatch(state, day: day, folder: .temporaryDirectory.appending(path: "sample-\(state.rawValue)"),
                                maker: built.map { "\($0.timeIntervalSince1970)" })
    }

    func stopLookingAround() {
        (sample, sampleApps, sampleRoutes, sampleMapRoutes, sampleWorkouts, sampleFaces) = (nil, nil, nil, nil, nil, nil)
        (sampleTrails, sampleNotices) = (nil, nil)
    }

    // MARK: Files

    /// A file that was opened, shared or picked: a route or a workout, told by what is in it.
    func open(_ url: URL) {
        let routeFiles = link.kind.routes, workoutFiles = link.kind.workouts, history = link.kind.history?.reader
        Task {
            switch await OpenedFile.read(url, routeFiles, workoutFiles, history) {
            case .route(let route, let file): await routes.add(route, file: file)
            case .workout(let workout): await workouts.add(workout)
            case .history: HistoryModel.shared.open(url)
            case .unreadable(.route): routes.refuse("No route in this file")
            case .unreadable(.workout): workouts.refuse("Not a workout file")
            }
        }
    }

    // MARK: The watch's settings

    var settings: SettingsModel { isSample ? sampleSettings.model : link.settings }

    /// Whether the watch gets the iPhone's calendar.
    var hasCalendar: Bool { isSample ? sampleHasCalendar : PhoneCalendar.shared.isOn }
    var isCalendarRefused: Bool { !isSample && PhoneCalendar.shared.isRefused }

    func setCalendar(_ isOn: Bool) {
        if isSample { sampleHasCalendar = isOn } else { PhoneCalendar.shared.set(isOn) }
        faces.follow(is12Hour: words.hasHalves, hasCalendar: isOn)
    }

    func refreshCalendar() {
        if !isSample { PhoneCalendar.shared.refresh() }
    }

    // MARK: Faces

    /// Puts a face on the watch, and before the first one the watch's half that shows it.
    func use(face id: String) {
        if let app = faceApp, app.onWatch == nil {
            faces.startsOver()
            apps.get(app, isWatchThere: watch.isConnected)
        }
        faces.use(id)
    }

    /// Fills a design in as somebody's words had it.
    func take(_ face: WishedFace) {
        if face.choices.slots.values.contains("event"), !hasCalendar { setCalendar(true) }
        faces.take(face)
    }

    /// Takes the face back while the watch's half is still on its way.
    func stopFace() {
        if let app = faceApp { apps.stop(app.id) }
        faces.stop()
    }

    /// New readings for the pictures of the faces.
    func readForFaces() async {
        let minute = now, hasCalendar = hasCalendar, isSample = isSample
        faces.follow(is12Hour: words.hasHalves, hasCalendar: hasCalendar)
        var data = await read { try FaceData($0, at: minute) } ?? FaceData()
        data.units = FaceData.Units(isImperial: words.isImperial, isFahrenheit: words.locale.measurementSystem == .us)
        data.utcOffset = TimeZone.current.secondsFromGMT() / 60
        if let percent = watch.battery { data.battery = percent }
        if hasCalendar, !isSample {
            data.event = await Task.detached { PhoneCalendar.next() }.value.map {
                FaceData.Event(at: $0.minuteOfDay, name: $0.title)
            }
        }
        faces.take(data)
        // Last: Home Assistant can take a moment, and the pictures do not wait for it.
        await readHomeValues()
    }

    /// The values of the home, for the faces' pictures and lists.
    func readHomeValues() async {
        guard !isSample else { return }
        let values = await home.faceValues()
        if !Task.isCancelled { link.faces.take(home: values) }
    }

    /// Where the values of the home are marked: LibreWatch's page in Home Assistant.
    func chooseHomeValues() {
        guard !isSample else { return }
        Task { await home.openIntegration() }
    }

    // MARK: Doing

    /// Asks the watch for what is new.
    func sync() async -> SyncResult {
        guard let sample else {
            let before = link.lastSync
            guard await link.syncNow() else { return .away }
            let arrival = Task { [link] () -> SyncResult in
                for await (last, isThere) in Observations({ (link.lastSync, link.phase == .ready) }) {
                    if last != before { return .done }
                    if !isThere { return .away }
                }
                return .underWay
            }
            // The first sync is long, and one behind a big app waits: the page does not stay for the end.
            let limit = Task {
                try await Task.sleep(for: .seconds(30))
                arrival.cancel()
            }
            defer { limit.cancel() }
            return await arrival.value
        }
        guard sample.state == .syncing else { return sample.state == .away ? .away : .done }
        try? sample.finishSync()
        sampleVersion += 1
        return .done
    }

    /// False when no watch answers.
    func ring() async -> Bool {
        guard isSample else { return await link.ringWatch() }
        guard watch.isConnected else { return false }
        sampleRingsUntil = .now + 30
        return true
    }

    func stopRinging() { isSample ? sampleRingsUntil = nil : link.stopRinging() }

    func send(_ kind: DataKind, isOn: Bool) {
        guard isSample else { return home.set(kind, isOn: isOn) }
        if isOn { sampleKinds.insert(kind) } else { sampleKinds.remove(kind) }
    }
}
