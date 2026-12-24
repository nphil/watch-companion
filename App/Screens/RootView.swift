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

    private enum Place { case today, activities, apps, watch }

    init(book: Book, link: LinkModel, home: HomeModel) {
        (self.book, self.link, self.home) = (book, link, home)
        _isIn = State(initialValue: link.watchID != nil)
    }

    var body: some View {
        Group {
            if book.isSample || isIn {
                places
            } else if Show.asked.sample == nil || Show.asked.sample == .new {
                ConnectView(book: book, link: link, done: enter)
            } else {
                Color.ground.ignoresSafeArea()
            }
        }
        .tint(.accent)
        .animation(.easeInOut(duration: 0.25), value: book.isSample || isIn)
        .onChange(of: link.watchID) { if $1 == nil { isIn = false } }
        .onChange(of: link.phase, initial: true) { book.noteConnection() }
        .task { await showAsked() }
        // A file another app opens in this one, or shares to it. The app's own links are `HomeOffer`'s.
        .onOpenURL { if $0.isFileURL { book.routes.open($0) } }
    }

    private var places: some View {
        TabView(selection: $place) {
            Tab(value: .today) { TodayView(book: book) } label: {
                Label("Today", image: "Clock")
            }
            Tab("Activities", image: "Route", value: .activities) { ActivitiesView(book: book) }
            if book.takesApps {
                Tab("Apps", image: "Apps", value: .apps) { AppsView(book: book) }
                    .badge(book.apps.list.updates.count)
            }
            Tab("Watch", image: "Watch", value: .watch) {
                if isIn || Show.asked.sample != nil {
                    WatchView(book: book, link: link, home: home, health: .shared)
                } else {
                    ConnectView(book: book, link: link, done: enter)
                }
            }
        }
        .id(book.isSample)
        .onChange(of: book.routes.request, initial: true) { if $1 != nil { place = .activities } }
        .sensoryFeedback(.success, trigger: book.apps.installs)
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
        case "acts", "activity", "hike", "run": place = .activities
        case "routes": book.routes.request = .list
        case "route": book.routes.request = book.routes.routes?.first.map { .route($0.id) }
        case "apps", "app", "source", "addsource", "maps", "addmap", "around", "aroundoff": place = .apps
        case "watch", "battery", "home", "health", "test", "logs", "settings", "choices", "wheel", "reorder",
             "remove", "faces", "face", "facevalues", "facehome", "facesending", "facefirst": place = .watch
        default: break
        }
    }
}
