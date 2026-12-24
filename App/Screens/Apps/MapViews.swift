import AppSources
import Outland
import SwiftUI

/// The maps on this iPhone, on the app's page: touching one offers what can be done with it.
struct MapsCard: View {
    var book: Book
    /// The app on the watch that shows the maps.
    var id: String
    var app: String
    var catalog: URL?
    var add: (URL) -> Void

    @State private var chosen: ShelfMap?

    var body: some View {
        let isShown = Binding<Bool>(get: { chosen != nil }, set: { if !$0 { chosen = nil } })
        Card {
            ForEach(book.apps.maps) { map in
                Button { chosen = map } label: { MapRow(map: map, waiting: waiting) }.buttonStyle(PressStyle())
            }
            if book.apps.canMakeMaps { AroundRow(book: book, app: id) }
            if let catalog {
                Button { add(catalog) } label: { Row("plus", "Add map", "") }.buttonStyle(PressStyle())
            }
        }
        .confirmationDialog(chosen?.info.name ?? "", isPresented: isShown, titleVisibility: .visible,
                            presenting: chosen) { map in
            actions(map)
        } message: { map in
            Text(map.info.credits.joined(separator: "\n"))
        }
    }

    /// A map waits for the app on the watch to fetch it, which it does only while it is open.
    private var waiting: String { book.watch.isConnected ? "Open \(app) on watch" : "Waiting for watch" }

    @ViewBuilder
    private func actions(_ map: ShelfMap) -> some View {
        Button(map.isForWatch ? "Take off watch" : "Put on watch") {
            book.apps.setForWatch(map.id, !map.isForWatch)
        }
        Button("Delete map", role: .destructive) { book.apps.removeMap(map.id) }
    }
}

/// "Map around me": the button, how far the map is, or why there is none.
private struct AroundRow: View {
    var book: Book
    var app: String

    @Environment(\.openURL) private var openURL

    var body: some View {
        switch book.apps.aroundJob {
        case nil: Button(action: start) { Row("location", "Map around me", "") }.buttonStyle(PressStyle())
        case .locating: busy(.waiting)
        case .making(let share): busy(.moving(share))
        case .failed(let failure): failed(failure)
        }
    }

    private func busy(_ phase: GetPhase) -> some View {
        Row(symbol: Image(systemName: "location"), title: "Map around me") {
            GetButton(phase: phase, isSmall: true, waiting: "Locating", get: start,
                      stop: book.apps.isAroundOurs ? { book.apps.stopAround() } : nil)
        }
    }

    private func failed(_ failure: AroundFailure) -> some View {
        Button { again(failure) } label: {
            Row(symbol: Image(systemName: "location"), title: "Map around me") {
                Text(failure.words).foregroundStyle(Color.bad)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityHint(failure == .notAllowed ? "Opens Settings" : "Try again")
    }

    private func start() { book.apps.mapAroundMe(for: app, isWatchThere: book.watch.isConnected) }

    private func again(_ failure: AroundFailure) {
        guard failure == .notAllowed else { return start() }
        // Back from Settings the row asks afresh.
        book.apps.stopAround()
        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
    }
}

private struct MapRow: View {
    var map: ShelfMap
    var waiting: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "map").font(.system(size: 18)).foregroundStyle(Color.ink2).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(map.info.name).foregroundStyle(Color.ink)
                Text(facts).font(.subheadline).foregroundStyle(Color.ink2).monospacedDigit()
                if isPartly {
                    Text("Close zoom from iPhone").font(.subheadline).foregroundStyle(Color.ink2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isPartly: Bool { map.isForWatch && !map.isWhole && map.state != .onPhone }

    private var facts: String {
        let state: String = switch map.state {
        case .onPhone: "On iPhone"
        case .waiting: waiting
        case .sending(let share): "\(Int((share * 100).rounded()))%"
        case .onWatch: "On watch"
        }
        return "\(sizeText(map.info.bytes)) · \(state)"
    }
}

/// The maps a source offers, with a field that narrows them down.
struct AddMapView: View {
    var book: Book
    var app: String
    var catalog: URL

    @State private var search = ""

    var body: some View {
        let found: [OfferedMap]? = book.apps.catalogs[catalog]?.search(search)
        ScrollView { content(found) }
            .fadesUnderBar()
            .background(Color.ground)
            .navigationTitle("Add map")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .task { await book.apps.loadCatalog(catalog) }
            .settles("addmap", when: found != nil)
    }

    private func content(_ found: [OfferedMap]?) -> some View {
        VStack(spacing: 14) {
            if let found {
                if found.isEmpty {
                    note("No results")
                } else {
                    rows(found)
                }
            } else {
                waiting
            }
            credits
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
    }

    private func rows(_ found: [OfferedMap]) -> some View {
        Card(inset: 16) {
            ForEach(found) { map in row(map) }
        }
    }

    private func row(_ map: OfferedMap) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(map.name).foregroundStyle(Color.ink)
                Text(facts(map)).font(.subheadline).foregroundStyle(Color.ink2)
            }
            Spacer(minLength: 0)
            GetButton(phase: phase(map), isSmall: true,
                      get: { book.apps.get(map, for: app, isWatchThere: book.watch.isConnected) },
                      stop: isDownloading(map) ? { book.apps.stopMap(map.id) } : nil)
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 68)
    }

    private func facts(_ map: OfferedMap) -> String {
        map.region.isEmpty ? sizeText(map.file.bytes) : "\(map.region) · \(sizeText(map.file.bytes))"
    }

    private func isDownloading(_ map: OfferedMap) -> Bool {
        if case .moving = book.apps.mapJobs[map.id] { return true }
        return false
    }

    private func phase(_ map: OfferedMap) -> GetPhase {
        switch book.apps.mapJobs[map.id] {
        case .moving(let share): return .moving(share)
        case .failed(let words): return .failed(words)
        case nil: break
        }
        if let kept: ShelfMap = book.apps.maps.first(where: { $0.id == map.id }) {
            switch kept.state {
            case .waiting: return .waiting
            case .sending(let share): return .moving(share)
            case .onWatch: return .done("On watch")
            case .onPhone: return .done("On iPhone")
            }
        }
        let isNewer: Bool = book.apps.maps.contains { book.apps.catalogs[catalog]?.update(of: $0.info)?.id == map.id }
        return .ask(isNewer ? "Update" : "Get")
    }

    @ViewBuilder
    private var waiting: some View {
        if book.apps.failedCatalogs.contains(catalog) {
            note("No connection")
            Button("Try again") { Task { await book.apps.loadCatalog(catalog) } }
                .fontWeight(.semibold).frame(minHeight: 44)
        } else {
            ProgressView().padding(.top, 60)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.ink2).padding(.top, 60)
    }

    /// Whom the maps on this iPhone come from: their data asks for it.
    @ViewBuilder
    private var credits: some View {
        let names: [String] = Set(book.apps.maps.flatMap(\.info.credits)).sorted()
        if !names.isEmpty {
            Text(names.joined(separator: "\n")).font(.footnote).foregroundStyle(Color.ink3)
                .multilineTextAlignment(.center).padding(.top, 12)
        }
    }
}
