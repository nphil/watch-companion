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
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var route: SavedRoute? { book.routes.item(id) }

    var body: some View {
        @Bindable var model: ShelfModel<SavedRoute> = book.routes
        GeometryReader { space in
            let height: CGFloat = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            // With heights below it smaller, so that a finger on them and the map are on screen together.
            let share: CGFloat = route?.ascent == nil ? 0.47 : 0.34
            let size: CGFloat = max(0, min(space.size.width - 32, share * height).rounded())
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
                       shape: shape, held: held, words: book.words).padding(.top, 16)
            if route.ascent != nil {
                ZStack {
                    if let shape, shape.profile != nil { HeightChart(shape: shape, words: book.words, held: $held) }
                }
                .frame(minHeight: 122).padding(.top, 16)
            }
            RouteSender(book: book, id: id).padding(.top, 20)
            if let shape, let start = shape.line.first, let seconds: Double = shape.profile?.seconds {
                WhenToGo(book: book, name: route.name, place: start, length: seconds, isNear: false)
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
                     size: Double(size), isNear: held != nil && !reducesMotion)
                .animation(.page, value: held == nil)
        } else {
            Circle().fill(Color.raised).frame(width: size, height: size)
        }
    }

    private var more: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let route {
                Menu("More", systemImage: "ellipsis") {
                    if let app: ListedApp = book.mapRoutes.app { mapMenu(route, app) } else { SendAgain(model: book.routes, id: id) }
                    ShareRoute(file: RouteFile(name: route.name) { [model = book.routes, id] in await model.line(id) })
                }
            }
        }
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
