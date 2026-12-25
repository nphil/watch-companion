import AppCore
import AppSources
import Outland
import SwiftUI

/// What puts a route on the watch: the one button, onto Outland's map where the watch has Outland, else into the watch's
/// own list. Below it, how the maps along the route stand.
struct RouteSender: View {
    var book: Book
    var id: String
    /// The maps it runs through. Nil until read.
    @State private var land: RouteLand?

    private var route: SavedRoute? { book.routes.item(id) }

    var body: some View {
        VStack(spacing: 12) {
            if let route { button(route) }
            if book.mapRoutes.app != nil, book.mapRoutes.route(id) != nil, let land {
                Card { RouteMapsRow(book: book, id: id, land: land) }
            }
        }
        .task(id: book.apps.maps) { await look() }
        .settles("routemap", when: isMapDrawn)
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

    private func look() async {
        guard book.mapRoutes.app != nil else { return }
        let found: RouteLand? = await book.mapRoutes.land(id)
        if !Task.isCancelled { land = found }
    }

    /// For the pictures: the watch has it all, or the map is held on its way.
    private var isMapDrawn: Bool {
        if Show.asked.value == nil { return book.mapRoutes.isOnWatch(id) && land?.missing.isEmpty == true }
        if case .making(let share) = book.mapRoutes.jobs[id] { return share > 0 && !book.mapRoutes.adding.contains(id) }
        return false
    }
}
