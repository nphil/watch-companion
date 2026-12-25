import AppCore
import AppSources
import SwiftUI

/// Where a page of this place leads.
enum AppsPlace: Hashable {
    case app(String, source: URL?)
    case source(URL)
    case addMap(app: String, catalog: URL)
}

/// The apps on the watch, what is new for them, and where they come from.
struct AppsView: View {
    var book: Book

    @State private var path: [AppsPlace] = []
    @State private var isAdding = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let model: AppsModel = book.apps
        let shown = Binding<String?>(get: { model.answer }, set: { model.answer = $0 })
        NavigationStack(path: $path) { overview }
            .modifier(Answer(text: shown))
            .sheet(isPresented: $isAdding) { AddSourceSheet(book: book) }
            .task(id: [book.watch.isConnected, phase == .active]) { if phase == .active { await model.appear() } }
            .task { await showAsked() }
            .settles("apps")
    }

    private var overview: some View {
        ScrollView { sections }
            .fadesUnderBar()
            .background(Color.ground)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await pull() }
            .navigationDestination(for: AppsPlace.self) { place in destination(place) }
    }

    private var sections: some View {
        let list: AppList = book.apps.list
        let cards: [String] = book.apps.cards
        let tiles: [ListedApp] = list.installed.filter { !cards.contains($0.id) }
        return VStack(spacing: 0) {
            PageTitle("Apps").padding(.bottom, 18)
            updates(cards.compactMap { list.app($0) })
            grid(tiles)
            if list.installed.isEmpty { none }
            SectionTitle("Sources")
            sources
            storage
        }
        .padding(.horizontal, 16).padding(.top, 44).padding(.bottom, 24)
        .animation(.page, value: cards)
    }

    private func updates(_ apps: [ListedApp]) -> some View {
        VStack(spacing: 12) {
            ForEach(apps) { app in
                UpdateCard(book: book, app: app) { path.append(.app(app.id, source: nil)) }
                    .transition(.opacity)
            }
        }
        .padding(.bottom, apps.isEmpty ? 0 : 18)
    }

    private func grid(_ apps: [ListedApp]) -> some View {
        let columns: [GridItem] = [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)]
        return LazyVGrid(columns: columns, spacing: 18) {
            ForEach(apps) { app in
                Button { path.append(.app(app.id, source: nil)) } label: { AppTile(app: app, pictures: book.apps.pictures) }
                    .buttonStyle(PressStyle())
            }
        }
    }

    /// Only once it is known: nothing flashes while the watch is still being asked.
    @ViewBuilder
    private var none: some View {
        if book.apps.watchApps != nil || !book.watch.isConnected {
            Text("No apps").font(.head(20)).foregroundStyle(Color.ink2).padding(.vertical, 40)
        }
    }

    private var sources: some View {
        Card {
            ForEach(book.apps.sources) { source in
                Button { path.append(.source(source.address)) } label: { SourceRow(source: source) }
                    .buttonStyle(PressStyle())
            }
            Button { isAdding = true } label: { Row("plus", "Add source", "") }
                .buttonStyle(PressStyle())
        }
    }

    @ViewBuilder
    private var storage: some View {
        if let free: Int = book.apps.watchApps?.freeBytes {
            Card { Row("internaldrive", "Storage", "\(sizeText(free)) free") }.padding(.top, 12)
        }
    }

    @ViewBuilder
    private func destination(_ place: AppsPlace) -> some View {
        switch place {
        case .app(let id, let source):
            AppPageView(book: book, id: id, source: source) { path.append($0) }
        case .source(let address):
            SourceView(book: book, address: address) { path.append(.app($0, source: address)) }
        case .addMap(let app, let catalog):
            AddMapView(book: book, app: app, catalog: catalog)
        }
    }

    private func pull() async {
        async let sync: Book.SyncResult = book.sync()
        let isRead: Bool = await book.apps.pull()
        let result: Book.SyncResult = await sync
        book.apps.answer = !isRead && result != .away ? "No connection" : result.words
    }

    private func showAsked() async {
        let outland = AppsPlace.app(SampleApps.outlandID, source: nil)
        switch Show.asked.page {
        case "app":
            path = [outland]
            if Show.asked.value != nil, let app = book.apps.list.app(SampleApps.outlandID) {
                book.apps.get(app, isWatchThere: true)
            }
        case "maps": path = [outland]
        case "around", "aroundoff":
            path = [outland]
            if Show.asked.value != nil || Show.asked.page == "aroundoff" {
                book.apps.mapAroundMe(for: SampleApps.outlandID, isWatchThere: true)
            }
        case "addmap":
            if let catalog = book.apps.list.app(SampleApps.outlandID)?.offer?.maps {
                path = [outland, .addMap(app: SampleApps.outlandID, catalog: catalog)]
            }
        case "source": path = [.source(SampleApps.trail)]
        case "addsource": isAdding = true
        default: break
        }
    }
}

/// The one app with something new, and its button.
private struct UpdateCard: View {
    var book: Book
    var app: ListedApp
    var open: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Button(action: open) {
                HStack(spacing: 16) {
                    AppPicture(app: app, size: 88, pictures: book.apps.pictures)
                    Text(app.name).font(.head(19)).foregroundStyle(Color.ink).titleSize()
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            AppGetButton(book: book, app: app)
        }
        .padding(16).panel()
    }
}

private struct AppTile: View {
    var app: ListedApp
    var pictures: StorePictures?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            AppPicture(app: app, size: 128, pictures: pictures)
                .frame(maxWidth: .infinity, minHeight: 160).panel(radius: 20)
            Text(app.name).font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink).lineLimit(2)
                .padding(.horizontal, 4)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct SourceRow: View {
    var source: AppSource

    var body: some View {
        let count: String = source.apps.isEmpty ? "" : "\(source.apps.count)"
        Row("link", source.name, count, isLink: true)
    }
}
