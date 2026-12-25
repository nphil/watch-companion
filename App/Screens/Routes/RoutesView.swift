import AppCore
import ScreenData
import SwiftUI
import UniformTypeIdentifiers

/// The routes on this iPhone, newest first.
struct RoutesView: View {
    var book: Book
    var open: (String) -> Void
    @State private var isPicking = false

    private static let files: [UTType] = ["gpx", "tcx", "kml", "kmz", "geojson", "fit"].compactMap {
        UTType(filenameExtension: $0)
    }

    var body: some View {
        @Bindable var model: ShelfModel<SavedRoute> = book.routes
        content
            .background(Color.ground)
            .navigationTitle("Routes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { adding }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: Self.files) { result in
                if case .success(let url) = result { book.open(url) }
            }
            .modifier(Answer(text: $model.answer))
            .settles("routes", when: model.items?.contains { book.mapRoutes.isOnWatch($0.id) } == true)
    }

    private var adding: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Add route", systemImage: "plus") {
                Button("Find trails", systemImage: "signpost.right.and.left", action: book.findTrails)
                Button("Draw on map", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath", action: book.drawRoute)
                Button("Open file", systemImage: "folder") { isPicking = true }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let routes: [SavedRoute] = book.routes.items ?? []
        if routes.isEmpty {
            VStack(spacing: 24) {
                Text("No routes").font(.head(20)).foregroundStyle(Color.ink2)
                MainButton(title: "Find trails", action: book.findTrails).frame(width: 220)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list(routes)
        }
    }

    private func list(_ routes: [SavedRoute]) -> some View {
        List {
            ForEach(routes) { route in line(route) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func line(_ route: SavedRoute) -> some View {
        let isOnWatch: Bool = book.mapRoutes.isOnWatch(route.id) || book.routes.isOnWatch(route)
        return Button { open(route.id) } label: { RouteRow(route: route, isOnWatch: isOnWatch, words: book.words) }
            .buttonStyle(PressStyle())
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.hair)
            .swipeActions {
                Button("Delete", role: .destructive) { book.routes.delete(route.id) }
            }
    }
}

private struct RouteRow: View {
    var route: SavedRoute
    var isOnWatch: Bool
    var words: Words

    var body: some View {
        HStack(spacing: 14) {
            LinePicture(line: route.line)
            VStack(alignment: .leading, spacing: 2) {
                Text(route.name).foregroundStyle(Color.ink)
                figures.font(.subheadline).foregroundStyle(Color.ink2).monospacedDigit()
            }
            Spacer(minLength: 8)
            if isOnWatch {
                Image("Watch").font(.system(size: 15)).foregroundStyle(Color.energy).accessibilityLabel("On watch")
            }
            Chevron()
        }
        .padding(.vertical, 6).frame(minHeight: 64).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var figures: some View {
        HStack(spacing: 12) {
            Text(words.distance(route.distance))
            if let ascent: Double = route.ascent {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.right").imageScale(.small).accessibilityLabel("Climb")
                    Text(words.height(ascent))
                }
            }
        }
    }
}
