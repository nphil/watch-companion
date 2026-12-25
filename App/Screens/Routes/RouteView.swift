import AppCore
import AppSources
import Outland
import ScreenData
import SwiftUI
import Trails
import WatchLink

/// One route: its way on the map, what it takes to walk it, its name, and the one button that puts it on the watch. A
/// finger on its heights walks along it.
struct RouteView: View {
    var book: Book
    var id: String
    @State private var shape: RouteShape?
    /// Metres from the start to the finger.
    @State private var held: Double?

    private var route: SavedRoute? { book.routes.item(id) }

    var body: some View {
        @Bindable var model: ShelfModel<SavedRoute> = book.routes
        GeometryReader { space in
            let height: CGFloat = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            let size: CGFloat = max(0, min(space.size.width - 32, 0.47 * height).rounded())
            ScrollView {
                if let route { page(route, size) }
            }
            .fadesUnderBar()
        }
        .background(Color.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { more }
        .modifier(Answer(text: $model.answer))
        .task(id: route?.id) { await load() }
        .settles("route", when: shape != nil)
    }

    private func load() async {
        guard let line: Route = await book.routes.line(id) else { return }
        shape = await Self.shape(of: line)
        if Show.asked.page == "routeheld", let share: Double = Show.asked.value, let shape { held = shape.metres * share / 100 }
    }

    @concurrent
    private static func shape(of route: Route) async -> RouteShape { RouteShape(route) }

    private func page(_ route: SavedRoute, _ size: CGFloat) -> some View {
        VStack(spacing: 0) {
            map(size)
            NameField(current: route.name) { book.routes.rename(id, to: $0) }.padding(.top, 18)
            WayFigures(metres: route.distance, profile: shape?.profile, isWaiting: shape == nil && route.ascent != nil,
                       shape: shape, held: held, words: book.words).padding(.top, 20)
            // Before the heights, so that it is on screen without scrolling.
            RouteSender(book: book, id: id).padding(.top, 22)
            if let shape, shape.profile != nil {
                HeightChart(shape: shape, words: book.words, held: $held).padding(16).panel().padding(.top, 24)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
        .settles("routeheld", when: held != nil)
    }

    @ViewBuilder
    private func map(_ size: CGFloat) -> some View {
        if let shape {
            let places: [Place] = shape.line.map { Place(latitude: $0.latitude, longitude: $0.longitude) }
            let finger: MapPlace? = held.flatMap { shape.place(at: $0) } ?? shape.line.first
            RouteMap(id: "route \(id)", route: places, dot: finger.map { Place(latitude: $0.latitude, longitude: $0.longitude) },
                     size: Double(size))
        } else {
            Circle().fill(Color.raised).frame(width: size, height: size)
        }
    }

    private var more: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let route, hasMenu(route) {
                Menu("More", systemImage: "ellipsis") {
                    if let app: ListedApp = book.mapRoutes.app { mapMenu(route, app) } else { SendAgain(model: book.routes, id: id) }
                }
            }
        }
    }

    private func hasMenu(_ route: SavedRoute) -> Bool {
        let canGoToList: Bool = book.routeList != nil && !route.isWanted
        guard book.mapRoutes.app != nil else { return canGoToList && book.routes.isOnWatch(route) }
        return canGoToList || book.mapRoutes.route(id) != nil
    }

    @ViewBuilder
    private func mapMenu(_ route: SavedRoute, _ app: ListedApp) -> some View {
        if let kept: ShelfRoute = book.mapRoutes.route(id) {
            if kept.state != .onWatch, book.watch.isConnected {
                Button("Open \(app.name) on watch", systemImage: "arrow.up.forward.app") { book.mapRoutes.open() }
            }
            Button("Take off watch", systemImage: "minus.circle") { book.mapRoutes.remove(id) }
        }
        if let list: String = book.routeList, !route.isWanted {
            let isThere: Bool = book.routes.isOnWatch(route)
            Button(isThere ? "Add to \(list) again" : "Add to \(list)", systemImage: "text.badge.plus") {
                book.routes.send(id, to: list)
            }
        }
    }
}
