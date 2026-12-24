import AppCore
import ScreenData
import SwiftUI

/// One route: its way on the map, its climb, its name, and the one button that puts it on the watch.
struct RouteView: View {
    var book: Book
    var id: String
    @State private var shape: RouteShape?

    private var route: SavedRoute? { book.routes.item(id) }

    var body: some View {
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
        .task(id: route?.id) { await load() }
        .settles("route", when: shape != nil)
    }

    private func load() async {
        guard let line = await book.routes.line(id) else { return }
        shape = await RouteShape.of(line)
    }

    private func page(_ route: SavedRoute, _ size: CGFloat) -> some View {
        VStack(spacing: 0) {
            map(size)
            NameField(current: route.name) { book.routes.rename(id, to: $0) }.padding(.top, 18)
            figures(route).padding(.top, 20)
            // Before the profile, so that it is on screen without scrolling.
            if book.takesRoutes {
                SendButton(model: book.routes, id: id, isConnected: book.watch.isConnected).padding(.top, 22)
            }
            if let shape, shape.heights.count > 1 {
                HeightProfile(heights: shape.heights, words: book.words).padding(.top, 24)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }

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
            if let route, book.routes.isOnWatch(route), !route.isWanted, book.takesRoutes {
                Menu("More", systemImage: "ellipsis") { SendAgain(model: book.routes, id: id) }
            }
        }
    }
}
