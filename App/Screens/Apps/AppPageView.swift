import AppCore
import AppSources
import SwiftUI

/// One app: what it is, its button, what is new, its maps where it has them, and deleting it.
struct AppPageView: View {
    var book: Book
    var id: String
    var source: URL?
    var open: (AppsPlace) -> Void

    @State private var asksToDelete = false
    @State private var isDeleting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.displayScale) private var scale

    var body: some View {
        let app: ListedApp? = book.apps.list.app(id, from: source)
        let isThere: Bool = app?.onWatch != nil
        ScrollViewReader { reader in
            ScrollView {
                if let app { content(app) }
            }
            .task { await showAsked(reader) }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete \(app?.name ?? "")?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Delete app", role: .destructive) { delete(app) }
        } message: {
            Text("Its settings are deleted too.")
        }
        .onChange(of: isThere) { if isDeleting && !isThere { dismiss() } }
        .settles("app", when: isDrawn(app))
    }

    /// For the pictures: the page shows the app, and the bar when one with a bar was asked for.
    private func isDrawn(_ app: ListedApp?) -> Bool {
        guard let app else { return false }
        if Show.asked.value == nil { return true }
        if case .moving? = app.button { return true }
        return false
    }

    private func content(_ app: ListedApp) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(app)
            about(app)
            pictures(app.offer?.pictures ?? [])
            news(app)
            maps(app)
            facts(app)
            deleteButton(app)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
    }

    private func head(_ app: ListedApp) -> some View {
        VStack(spacing: 0) {
            AppPicture(app: app, size: 176, pictures: book.apps.pictures).padding(.bottom, 20)
            Text(app.name).font(.head(29, like: .title)).foregroundStyle(Color.ink).titleSize()
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if let maker: String = app.offer?.maker { Text(maker).foregroundStyle(Color.ink2) }
            AppGetButton(book: book, app: app).padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func about(_ app: ListedApp) -> some View {
        if let text: String = app.offer?.about, !text.isEmpty {
            // At the large accessibility sizes two lines hold only a few words: then it is shown whole.
            let lines: Int? = textSize.isAccessibilitySize ? nil : 2
            Text(text).foregroundStyle(Color.ink).lineLimit(lines).padding(.top, 20).padding(.horizontal, 2)
        }
    }

    @ViewBuilder
    private func pictures(_ pictures: [URL]) -> some View {
        if !pictures.isEmpty {
            let glass: CGFloat = WatchPart.disc.display(within: 172, scale)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(pictures, id: \.self) { url in
                        WatchFront(part: .disc, glass: glass) { RemotePicture(url: url, isPixels: true) { Color.clear } }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .frame(height: 172).padding(.horizontal, -16).padding(.top, 18)
        }
    }

    @ViewBuilder
    private func news(_ app: ListedApp) -> some View {
        if app.hasUpdate, let version: OfferedApp.Version = app.newest, !version.notes.isEmpty {
            SectionTitle("New in \(version.name)")
            Text(version.notes).foregroundStyle(Color.ink2).padding(.horizontal, 2)
        }
    }

    @ViewBuilder
    private func maps(_ app: ListedApp) -> some View {
        if app.offer?.feature == AppsModel.outland, app.onWatch != nil, book.apps.hasMapsRoom {
            SectionTitle("Maps").id("maps")
            MapsCard(book: book, id: app.id, app: app.name, catalog: app.offer?.maps) { catalog in
                open(.addMap(app: app.id, catalog: catalog))
            }
            routes
        }
    }

    /// To the one place where routes are, with how many Outland has.
    private var routes: some View {
        let count: Int = book.mapRoutes.routes.count { $0.state == .onWatch }
        return Card {
            Button { book.routes.request = .list } label: {
                Row("point.topleft.down.to.point.bottomright.curvepath", "Routes", count > 0 ? "\(count) on watch" : "", isLink: true)
            }
            .buttonStyle(PressStyle())
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private func facts(_ app: ListedApp) -> some View {
        if let bytes: Int = app.bytes {
            Card { Row("shippingbox", "Size", sizeText(bytes)) }.padding(.top, 30)
        }
    }

    @ViewBuilder
    private func deleteButton(_ app: ListedApp) -> some View {
        if app.onWatch != nil {
            let isAway: Bool = !book.watch.isConnected
            Button {
                if isAway { book.apps.answer = "Watch not connected" } else { asksToDelete = true }
            } label: {
                Text("Delete app").font(.system(.body, weight: .semibold)).foregroundStyle(Color.bad)
                    .frame(maxWidth: .infinity, minHeight: 50).background(Color.panel, in: .capsule)
            }
            .buttonStyle(PressStyle()).opacity(isAway ? 0.5 : 1).padding(.top, 12)
        }
    }

    private func delete(_ app: ListedApp?) {
        guard let app else { return }
        isDeleting = true
        book.apps.delete(app)
    }

    private func showAsked(_ reader: ScrollViewProxy) async {
        guard ["maps", "around", "aroundoff"].contains(Show.asked.page) else { return }
        try? await Task.sleep(for: .milliseconds(600))
        reader.scrollTo("maps", anchor: .top)
        Show.settled()
    }
}
