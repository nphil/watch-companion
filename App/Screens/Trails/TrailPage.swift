import AppCore
import AppSources
import MapKit
import ScreenData
import SwiftUI
import Trails
import WatchLink

/// One trail, in the panel under the map: what it takes to walk it, its heights for a finger to walk along, and the
/// button that saves it and puts it on the watch.
struct TrailPage: View {
    var book: Book
    @Bindable var visit: TrailVisit

    private var trail: Trail { visit.trail }
    private var saved: SavedRoute? { book.routes.saved(as: visit.key) }

    var body: some View {
        @Bindable var routes: ShelfModel<SavedRoute> = book.routes
        ScrollView {
            VStack(spacing: 0) {
                WayFigures(metres: visit.metres, isOpenEnded: trail.isOpenEnded, profile: visit.shape?.profile ?? known,
                           isWaiting: visit.failure == nil, shape: visit.shape, held: visit.held, words: book.words)
                heights.padding(.top, 16)
                sender.padding(.top, 18)
                Card {
                    if !trail.isLoop { SwitchRow(symbol: "arrow.left.and.right", title: "There and back", isOn: $visit.walk.isBothWays) }
                    Button(action: showWay) { Row("car", "Directions", away.map(book.words.distance) ?? "", isLink: true) }
                        .buttonStyle(PressStyle())
                    if let sunset { Row("sunset", "Sunset", sunset) }
                }
                .padding(.top, 18)
                TrailCredits(isWhole: true)
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .containerBackground(.clear, for: .navigation)
        .navigationTitle(trail.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { title }
            actions
        }
        .modifier(Answer(text: $routes.answer))
        .sensoryFeedback(.success, trigger: saved?.id) { _, new in new != nil }
        .settles("trail", when: visit.shape != nil)
        .settles("trailheld", when: visit.held != nil)
        .settles("trailsaved", when: saved.map { book.mapRoutes.isOnWatch($0.id) } == true)
        .task(id: visit.shape == nil) { showAsked() }
    }

    /// The list has them already, for the plain way.
    private var known: TrailProfile? { book.trails.profiles[trail].map(visit.walk.profile) }

    private var title: some View {
        VStack(spacing: 1) {
            Text(trail.name).font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
            HStack(spacing: 5) {
                if let grade: TrailGrade = (visit.shape?.profile ?? known)?.grade {
                    Circle().fill(grade.effort.color).frame(width: 8, height: 8)
                    Text("\(grade.title), \(way)")
                } else {
                    Text(way.prefix(1).uppercased() + way.dropFirst())
                }
            }
            .font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
        }
        .fixedPlaceSize().accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var way: String { trail.isLoop ? "loop" : visit.walk.isBothWays ? "there and back" : "one way" }

    /// Metres from here. Nil when nobody knows, or it is a journey.
    private var away: Double? { book.trails.rows.first { $0.id == trail.id }?.away }

    /// Today's. Not for a trail a journey away: it may have another clock.
    private var sunset: String? {
        guard away != nil else { return nil }
        let place = Place(latitude: trail.start.latitude, longitude: trail.start.longitude)
        return Sun.daylight(day: book.today, at: place, offset: TimeZone.current.secondsFromGMT()).map { book.words.time($0.set) }
    }

    // MARK: Heights

    @ViewBuilder
    private var heights: some View {
        ZStack {
            if let shape = visit.shape {
                if shape.profile != nil {
                    HeightChart(shape: shape, words: book.words, held: $visit.held).transition(.opacity)
                }
            } else if let failure: AroundFailure = visit.failure {
                Button(failure == .noConnection ? failure.words : "Try again", systemImage: "arrow.clockwise") {
                    Task { await book.trails.loadAgain() }
                }
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.bad).frame(minHeight: 44)
            } else {
                ProgressView()
            }
        }
        .frame(minHeight: 122).animation(.easeOut(duration: 0.25), value: visit.shape == nil)
    }

    // MARK: Saving and sending

    /// Until it is saved the button saves it, too; then it is the route's.
    @ViewBuilder
    private var sender: some View {
        if let saved {
            RouteSender(book: book, id: saved.id)
        } else if canSend {
            GetButton(phase: isPreparing ? .waiting : .ask("Send to watch"), waiting: "Preparing", get: send)
        }
    }

    private var canSend: Bool { book.mapRoutes.app != nil || book.routeList != nil }
    /// Asked for before its line was there.
    @State private var isPreparing = false

    private var actions: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(saved == nil ? "Save" : "Saved", systemImage: saved == nil ? "bookmark" : "bookmark.fill", action: toggleSaved)
                .disabled(visit.shape == nil && saved == nil)
            Menu("More", systemImage: "ellipsis") {
                Button("Reverse", systemImage: "arrow.uturn.left") { visit.walk.isReversed.toggle() }
                if let walked: Route = visit.walked { ShareRoute(file: RouteFile(name: trail.name) { walked }) }
            }
        }
    }

    private func toggleSaved() {
        if let saved { book.routes.delete(saved.id) } else { Task { await save() } }
    }

    @discardableResult
    private func save() async -> String? {
        if let saved { return saved.id }
        guard let walked: Route = visit.walked else { return nil }
        return await book.routes.keep(walked, as: visit.key)
    }

    private func send() {
        guard !isPreparing else { return }
        isPreparing = true
        Task {
            defer { isPreparing = false }
            if visit.walked == nil { await book.trails.loadAgain() }
            guard let id = await save() else { return }
            if book.mapRoutes.app != nil {
                book.mapRoutes.add(id, isWatchThere: book.watch.isConnected)
            } else {
                book.routes.send(id)
            }
        }
    }

    /// To where it begins, in Apple's maps.
    private func showWay() {
        let start = visit.shape?.line.first ?? trail.start
        let item = MKMapItem(location: CLLocation(latitude: start.latitude, longitude: start.longitude), address: nil)
        item.name = trail.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    private func showAsked() {
        guard let shape = visit.shape, let page: String = Show.asked.page else { return }
        if page == "trailheld" { visit.held = shape.metres * (Show.asked.value ?? 40) / 100 }
        if page == "trailsaved", saved == nil { send() }
    }
}
