import AppCore
import ScreenData
import SwiftUI

/// One route: its way on the map, its climb, its name, and the one button that puts it on the watch.
struct RouteView: View {
    var book: Book
    var id: String
    @State private var shape: RouteShape?
    @State private var name = ""
    @FocusState private var isNaming: Bool

    private var route: SavedRoute? { book.routes.routes?.first { $0.id == id } }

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
        .onChange(of: route?.name, initial: true) { name = route?.name ?? "" }
        .onChange(of: isNaming) { if !isNaming { rename() } }
        .onDisappear { rename() }
        .settles("route", when: shape != nil)
    }

    private func load() async {
        guard let line = await book.routes.line(id) else { return }
        shape = await RouteShape.of(line)
    }

    private func rename() {
        book.routes.rename(id, to: name)
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = route?.name ?? "" }
    }

    private func page(_ route: SavedRoute, _ size: CGFloat) -> some View {
        VStack(spacing: 0) {
            map(size)
            naming.padding(.top, 18)
            figures(route).padding(.top, 20)
            // Before the profile, so that it is on screen without scrolling.
            if book.takesRoutes { button(route).padding(.top, 22) }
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

    private var naming: some View {
        TextField("Name", text: $name)
            .font(.head(27, like: .title)).tracking(-0.5).foregroundStyle(Color.ink).titleSize()
            .multilineTextAlignment(.center).submitLabel(.done).focused($isNaming)
            .accessibilityLabel("Name")
    }

    private func figures(_ route: SavedRoute) -> some View {
        HStack(alignment: .top, spacing: 8) {
            figure(book.words.distance(route.distance), "Distance")
            if let ascent: Double = route.ascent { figure(book.words.height(ascent), "Ascent") }
        }
        .titleSize()
    }

    private func figure(_ value: String, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.head(24, like: .title2)).foregroundStyle(Color.ink).tracking(-0.3)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.subheadline).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    // MARK: To the watch

    private func button(_ route: SavedRoute) -> some View {
        let waiting: String? = book.watch.isConnected ? nil : "Sends when connected"
        return GetButton(phase: phase(route), waiting: waiting,
                         get: { book.routes.send(id) }, stop: { book.routes.stop(id) })
    }

    private func phase(_ route: SavedRoute) -> GetPhase {
        if let share: Double = book.routes.progress[id] { return .moving(share) }
        if route.isWanted { return .waiting }
        switch route.failure {
        case .refused: return .failed("Not accepted")
        case .silent: return .failed("No answer")
        case nil: break
        }
        return isOnWatch(route) ? .done("On watch") : .ask("Send to watch")
    }

    private func isOnWatch(_ route: SavedRoute) -> Bool {
        route.sentTo != nil && route.sentTo == book.routes.serial
    }

    private var more: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let route, isOnWatch(route), !route.isWanted, book.takesRoutes {
                Menu("More", systemImage: "ellipsis") {
                    Button("Send again", systemImage: "arrow.clockwise") { book.routes.send(id) }
                }
            }
        }
    }
}
