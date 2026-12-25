import ScreenData
import SwiftUI

/// Everywhere somebody has been, on one map over everything: the lines of all activities, a strip of all years under them
/// for a finger to move through time, and a card for what was touched.
struct WaysMap: View {
    var book: Book
    @State private var model: WaysModel?
    @State private var lines: WaysLines?
    @State private var path: [ActivityRow] = []
    @State private var isSatellite = false
    @State private var stripHeight: CGFloat = 90
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { space in
                let top: CGFloat = space.safeAreaInsets.top + 60
                let bottom: CGFloat = space.safeAreaInsets.bottom + stripHeight + 8
                ZStack {
                    Color.ground
                    if let model, let lines {
                        WaysMapLayer(model: model, lines: lines, covered: (top, bottom), isSatellite: isSatellite)
                    }
                }
                .ignoresSafeArea()
            }
            .overlay(alignment: .top) { controls }
            .overlay(alignment: .bottom) {
                if let model { WaysBottom(book: book, model: model, stripHeight: $stripHeight) { path.append($0) } }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ActivityRow.self) { ActivityView(book: book, row: $0, known: nil) }
        }
        .tint(.accent)
        .task(id: book.edition) { await load() }
        // An activity saved as a route: its page opens below this one.
        .onChange(of: book.routes.request) { if $1 != nil { dismiss() } }
        .settles("ways", "waysyear", "waystouched", when: model != nil)
    }

    private var controls: some View {
        HStack(alignment: .top) {
            Button("Close", systemImage: "xmark") { dismiss() }.modifier(RoundGlass())
            Spacer()
            VStack(spacing: 0) {
                Button("Show all", systemImage: "arrow.up.left.and.arrow.down.right") { model?.showAll() }
                    .modifier(RoundGlass(isAlone: false))
                Button(isSatellite ? "Map" : "Satellite", systemImage: isSatellite ? "map.fill" : "globe.americas.fill") {
                    isSatellite.toggle()
                }
                .modifier(RoundGlass(isAlone: false))
            }
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }

    private func load() async {
        guard let page = await book.read({ try $0.ways() }) else { return }
        let made = await WaysLines.make(page)
        guard !Task.isCancelled else { return }
        (model, lines) = (WaysModel(page, after: model), made)
        showAsked()
    }

    /// For the pictures: a month in the past, or the card of the newest way.
    private func showAsked() {
        guard let model, let asked: String = Show.asked.page else { return }
        let count = model.page.months.count
        if asked == "waysyear" { model.hold(Int(Double(count) * (Show.asked.value ?? 45) / 100)) }
        if asked == "waystouched", let way = model.page.ways.last {
            model.touch(way.line[way.line.count / 2], within: 30)
        }
    }
}

/// Only this is made again while a finger moves through time.
private struct WaysMapLayer: View {
    var model: WaysModel
    var lines: WaysLines
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool

    var body: some View {
        WaysMapView(model: model, lines: lines, shown: model.shown, touched: model.touched.map(\.id), fit: model.fit,
                    covered: covered, isSatellite: isSatellite)
    }
}

/// The card of what was touched, the month under the finger, and the strip of all years.
private struct WaysBottom: View {
    var book: Book
    var model: WaysModel
    @Binding var stripHeight: CGFloat
    var open: (ActivityRow) -> Void
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(spacing: 8) {
            if !model.touched.isEmpty {
                WaysCard(ways: model.touched, words: book.words, today: book.today, open: open)
                    .transition(reducesMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
            }
            if let held = model.held {
                Text(book.words.month(held, of: model.page.firstYear))
                    .font(.system(.headline)).monospacedDigit().foregroundStyle(Color.ink)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .fixedPlaceSize().accessibilityHidden(true)
            }
            WaysStrip(model: model, words: book.words)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripHeight = $0 }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .animation(.settle, value: model.touched.map(\.id))
    }
}

/// What was touched: one activity, or how often the way was taken and each time, newest first.
private struct WaysCard: View {
    var ways: [WaysPage.Way]
    var words: Words
    var today: Int
    var open: (ActivityRow) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if ways.count > 1 {
                Text("\(ways.count) activities").font(.head(19)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }
                }
                .frame(maxHeight: 232)
            } else {
                rows
            }
        }
        .padding(.horizontal, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }

    private var rows: some View {
        LazyVStack(spacing: 0) {
            ForEach(ways) { way in
                Button { open(way.row) } label: { WayRow(row: way.row, words: words, today: today) }
                    .buttonStyle(PressStyle())
                if way.id != ways.last?.id { Hairline().padding(.leading, 40) }
            }
        }
    }
}

/// Name and day, and at the right distance and time.
private struct WayRow: View {
    var row: ActivityRow
    var words: Words
    var today: Int
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.doing.symbol).font(.system(size: 18)).foregroundStyle(Color.accent).frame(width: 28)
                .accessibilityHidden(true)
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    name
                    Text(figures).font(.subheadline).foregroundStyle(Color.ink2)
                }
                Spacer(minLength: 0)
            } else {
                name
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(row.distance.map(words.distance) ?? words.length(row.length)).fontWeight(.semibold).foregroundStyle(Color.ink)
                    if row.distance != nil { Text(words.length(row.length)).font(.subheadline).foregroundStyle(Color.ink2) }
                }
            }
            Chevron()
        }
        .monospacedDigit()
        .padding(.vertical, 8).frame(minHeight: 60).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
            Text(words.when(row.day, today: today)).font(.subheadline).foregroundStyle(Color.ink2)
        }
    }

    private var figures: String {
        [row.distance.map(words.distance), words.length(row.length)].compactMap(\.self).joined(separator: ", ")
    }
}

/// The page Activities' way in: the round button beside "Trails" once some activity has a line, and the map it opens.
struct WaysEntry<Content: View>: View {
    var book: Book
    @ViewBuilder var content: (WaysButton?) -> Content
    @State private var hasWays = false
    @State private var isShown = false

    var body: some View {
        content(hasWays ? WaysButton(open: { isShown = true }) : nil)
            .fullScreenCover(isPresented: $isShown) { WaysMap(book: book) }
            .task(id: book.edition) {
                let found = await book.read { try $0.hasWays() } ?? false
                if found, !hasWays, Show.asked.page?.hasPrefix("ways") == true { isShown = true }
                hasWays = found
            }
    }
}

struct WaysButton: View {
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "map").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink)
                .frame(width: 44, height: 44).background(Color.raised, in: .circle)
        }
        .buttonStyle(PressStyle()).accessibilityLabel("Map of activities")
    }
}
