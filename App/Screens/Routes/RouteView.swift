import AppCore
import AppSources
import Outland
import ScreenData
import SwiftUI

/// One route: its way on the map, its climb, its name, and the one button that puts it on the watch: onto Outland's map
/// where the watch has Outland, else into the watch's own list.
struct RouteView: View {
    var book: Book
    var id: String
    @State private var shape: RouteShape?
    /// The maps it runs through. Nil until read.
    @State private var land: RouteLand?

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
        .task(id: book.apps.maps) { await look() }
        .settles("route", when: shape != nil)
        .settles("routemap", when: shape != nil && isMapDrawn)
    }

    /// For the pictures: the watch has it all, or the map is held on its way.
    private var isMapDrawn: Bool {
        if Show.asked.value == nil { return book.mapRoutes.isOnWatch(id) && land?.missing.isEmpty == true }
        if case .making(let share) = book.mapRoutes.jobs[id] { return share > 0 && !book.mapRoutes.adding.contains(id) }
        return false
    }

    private func load() async {
        guard let line = await book.routes.line(id) else { return }
        shape = await RouteShape.of(line)
    }

    private func look() async {
        guard book.mapRoutes.app != nil else { return }
        let found: RouteLand? = await book.mapRoutes.land(id)
        if !Task.isCancelled { land = found }
    }

    private func page(_ route: SavedRoute, _ size: CGFloat) -> some View {
        VStack(spacing: 0) {
            map(size)
            NameField(current: route.name) { book.routes.rename(id, to: $0) }.padding(.top, 18)
            figures(route).padding(.top, 20)
            // Before the profile, so that it is on screen without scrolling.
            button(route).padding(.top, 22)
            if book.mapRoutes.app != nil, book.mapRoutes.route(id) != nil, let land {
                Card { RouteMapsRow(book: book, id: id, land: land) }.padding(.top, 12)
            }
            if let shape, shape.heights.count > 1 {
                HeightProfile(heights: shape.heights, words: book.words).padding(.top, 24)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }

    /// Whichever way it is on right now shows its progress.
    @ViewBuilder
    private func button(_ route: SavedRoute) -> some View {
        if let app: ListedApp = book.mapRoutes.app, !isGoingToList(route) {
            MapRouteButton(book: book, app: app, id: id)
        } else if book.routeList != nil {
            SendButton(model: book.routes, id: id, isConnected: book.watch.isConnected)
        }
    }

    private func isGoingToList(_ route: SavedRoute) -> Bool { route.isWanted || book.routes.progress[id] != nil }

    @ViewBuilder
    private func map(_ size: CGFloat) -> some View {
        if let shape {
            RouteMap(id: "route \(id)", route: shape.places, dot: shape.places.first, size: Double(size))
        } else {
            Circle().fill(Color.raised).frame(width: size, height: size)
        }
    }

    private func figures(_ route: SavedRoute) -> some View {
        HStack(alignment: .top, spacing: 8) {
            NamedFigure(value: book.words.distance(route.distance), name: "Distance")
            if let ascent: Double = route.ascent { NamedFigure(value: book.words.height(ascent), name: "Ascent") }
        }
        .titleSize()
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
