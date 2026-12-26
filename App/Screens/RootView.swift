import ScreenData
import SwiftUI

/// The places, or the connecting page while there is no watch.
struct RootView: View {
    var book: Book
    var link: LinkModel
    var home: HomeModel
    /// A watch was met before, and the person is past the connecting page.
    @State private var isIn: Bool
    @State private var place = Place.today
    /// The page a widget was touched for.
    @State private var goal: Goal?

    private enum Place { case today, activities, apps, watch }

    init(book: Book, link: LinkModel, home: HomeModel) {
        (self.book, self.link, self.home) = (book, link, home)
        _isIn = State(initialValue: link.watchID != nil)
    }

    var body: some View {
        Group {
            #if DEBUG
            if Gallery.isAsked { Gallery(book: book) } else { front }
            #else
            front
            #endif
        }
        .tint(.accent)
        .animation(.easeInOut(duration: 0.25), value: book.isSample || isIn)
        .onChange(of: link.watchID) { if $1 == nil { isIn = false } }
        .onChange(of: link.phase, initial: true) { book.noteConnection() }
        .task { await showAsked() }
        // A file another app opens in this one or shares to it, or a widget. Pairing links are `HomeOffer`'s.
        .onOpenURL { url in
            if url.isFileURL { book.open(url) } else if let goal = Goal(url) { open(goal) }
        }
    }

    @ViewBuilder
    private var front: some View {
        if book.isSample || isIn {
            places
        } else if Show.asked.sample == nil || Show.asked.sample == .new {
            ConnectView(book: book, link: link, done: enter)
        } else {
            Color.ground.ignoresSafeArea()
        }
    }

    private var places: some View {
        @Bindable var book: Book = book
        return TabView(selection: $place) {
            Tab(value: .today) { TodayView(book: book, goal: $goal) } label: {
                Label("Today", image: "Clock")
            }
            Tab("Activities", image: "Route", value: .activities) { ActivitiesView(book: book) }
            if book.takesApps {
                Tab("Apps", image: "Apps", value: .apps) { AppsView(book: book) }
                    .badge(book.apps.list.updates.count)
            }
            Tab("Watch", image: "Watch", value: .watch) {
                if isIn || Show.asked.sample != nil {
                    WatchView(book: book, link: link, home: home, health: .shared, goal: $goal)
                } else {
                    ConnectView(book: book, link: link, done: enter)
                }
            }
        }
        .id(book.isSample)
        .fullScreenCover(isPresented: $book.isFindingTrails) { TrailsView(book: book) }
        .onChange(of: book.routes.request, initial: true) { if $1 != nil { place = .activities } }
        .onChange(of: book.workouts.request, initial: true) { if $1 != nil { place = .activities } }
        .onChange(of: HistoryModel.shared.isAsked, initial: true) { if $1 { place = .watch } }
        .onChange(of: book.isAskedForFaces, initial: true) { if $1 { place = .watch } }
        .onChange(of: book.isChoosingLook) { if $1 { place = .today } }
        .sensoryFeedback(.success, trigger: book.apps.installs)
    }

    private func open(_ goal: Goal) {
        guard isIn else { return }
        switch goal {
        case .today, .sleep: (place, self.goal) = (.today, goal)
        case .battery: (place, self.goal) = (.watch, goal)
        case .apps: place = book.takesApps ? .apps : .today
        case .routes: book.routes.request = .list
        case .workouts: book.workouts.request = .list
        }
    }

    private func enter() {
        isIn = true
        place = .today
        book.stopLookingAround()
    }

    private func showAsked() async {
        guard let state = Show.asked.sample, state != .new, !book.isSample else { return }
        await book.lookAround(state, day: SampleWatch.pictureDay)
        switch Show.asked.page {
        case "acts", "activity", "hike", "run", "trip", "tripheld", "tripheart", "tripsatellite", "tripbreak", "log", "logheld", "logsearch", "records", "ways", "waysyear", "waystouched",
             "trends", "trendsheld", "trendsopen":
            place = .activities
        case "routes": book.routes.request = .list
        case let page? where page.hasPrefix("trail"): book.findTrails()
        case let page? where page.hasPrefix("draw"): book.drawRoute()
        case "route", "routemap", "routeheld": book.routes.request = book.routes.items?.first.map { .item($0.id) }
        case "workouts": book.workouts.request = .list
        case "workoutwords": book.planWorkout("10 min warm up, 6 x 800 m hard, 2 min easy, 10 min cool down")
        case "facewords": book.makeFace("Mountains with my heart rate, sunset, white")
        case "facewordsmany": book.makeFace("Deco, heart rate, steps, moon, stress, time in Tokyo")
        case "workout", "workout-step": book.workouts.request = book.workouts.items?.first.map { .item($0.id) }
        case "apps", "app", "source", "addsource", "maps", "addmap", "around", "aroundoff": place = .apps
        case "watch", "battery", "home", "health", "history", "test", "logs", "notices", "notifications", "notificationsnew",
             "noticelog", "settings", "choices", "wheel", "reorder", "remove", "controls", "faces", "face", "facevalues",
             "facehome", "facesending", "facefirst": place = .watch
        default: break
        }
    }
}
