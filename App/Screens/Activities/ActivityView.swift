import ScreenData
import SwiftUI

/// One activity: its ring, and what it was as a whole or at the moment under the finger.
struct ActivityView: View {
    var book: Book
    @State private var row: ActivityRow
    @State private var page: ActivityPage?
    @State private var history: WayHistory?
    @State private var clicks = Clicks.night
    @State private var asksToDelete = false
    @State private var bars: [ActivityPage.Bar] = []
    /// Where the hand stands, 0 to 1. It stays where the finger left it.
    @State private var hand = 0.5
    @State private var isHeld = false
    @State private var touches = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    init(book: Book, row: ActivityRow, known: ActivityPage?) {
        self.book = book
        _row = State(initialValue: row)
        _page = State(initialValue: known)
        _bars = State(initialValue: known?.bars(144) ?? [])
        if Show.asked.page == "hike" || Show.asked.page == "run", let value = Show.asked.value, value <= 100 {
            _hand = State(initialValue: value / 100)
            _isHeld = State(initialValue: true)
        }
    }

    var body: some View {
        GeometryReader { space in
            let height = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            let layout = ActivityLayout.page(min(space.size.width - 24, 0.47 * height).rounded())
            ScrollViewReader { scroller in
                ScrollView {
                    if let page { content(page, layout) }
                }
                .task(id: page != nil) { await show(scroller) }
            }
            .fadesUnderBar()
        }
        .background(Color.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { more }
        .task {
            let id = row.id
            if page == nil {
                page = await book.read { try $0.activity(id) } ?? nil
                bars = page?.bars(144) ?? []
            }
            history = await book.read { try $0.history(ofActivity: id) } ?? nil
        }
        .confirmationDialog("Delete activity", isPresented: $asksToDelete, titleVisibility: .hidden) {
            Button("Delete activity", role: .destructive) { Task { await delete() } }
        }
        .task(id: touches) {
            guard touches > 0, (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            isHeld = false
        }
        .sensoryFeedback(.selection, trigger: isHeld)
        .settles("hike", "run", when: page != nil)
    }

    private func content(_ page: ActivityPage, _ layout: ActivityLayout) -> some View {
        let moment = isHeld ? page.moment(at: hand) : nil
        return VStack(spacing: 0) {
            ring(page, layout)
            VStack(spacing: 4) {
                NameField(current: row.title, rename: { rename($0) }, clear: { rename(nil) })
                Text(moment.map { book.words.time($0.minute) } ?? times).foregroundStyle(Color.ink2).monospacedDigit()
            }
            .padding(.top, 18)
            figures(page, moment).padding(.top, 20)
            if !page.strips.isEmpty {
                ActivityStrips(page: page, words: book.words, share: isHeld ? hand : nil, move: { hold($0) }, tap: { tap($0) })
                    .padding(.top, 30).id(Part.strips)
            }
            if !page.splits.isEmpty || !page.laps.isEmpty {
                ActivitySplits(page: page, words: book.words).id(Part.splits)
            }
            if !page.zones.isEmpty { Zones(zones: page.zones, words: book.words) }
            ActivityFigures(facts: page.facts, doing: row.doing, words: book.words).padding(.top, 30).id(Part.figures)
            if let history {
                SameWayCard(history: history, today: book.today, words: book.words).padding(.top, 12)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }

    /// For the pictures: `hike.101` and on open the page further down.
    private enum Part: Int { case strips = 101, splits, figures }

    private func show(_ scroller: ScrollViewProxy) async {
        guard page != nil, let value = Show.asked.value, let part = Part(rawValue: Int(value)) else { return }
        // Once the page is laid out.
        try? await Task.sleep(for: .milliseconds(100))
        scroller.scrollTo(part, anchor: .top)
    }

    private var more: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if let page {
                Menu("More", systemImage: "ellipsis") {
                    if page.hasRoute {
                        Button("Save as route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                            Task { await saveRoute() }
                        }
                        ShareLink(item: file, preview: SharePreview(row.title)) { Label("GPX file", systemImage: "square.and.arrow.up") }
                    }
                    ShareLink(item: picture(page), preview: SharePreview(row.title)) { Label("Picture", systemImage: "photo") }
                    Button("Delete activity", systemImage: "trash", role: .destructive) { asksToDelete = true }
                }
            }
        }
    }

    private var file: ActivityFile {
        ActivityFile(name: row.title) { [book, id = row.id] in await book.read { try $0.recording(ofActivity: id) } ?? nil }
    }

    private func picture(_ page: ActivityPage) -> ActivityPicture {
        ActivityPicture(page: page, name: row.title, date: book.words.longDate(row.day, today: book.today),
                        words: book.words, colorScheme: colorScheme)
    }

    private func saveRoute() async {
        let id = row.id
        guard let activity = await book.read({ try $0.recording(ofActivity: id) }) ?? nil else { return }
        await book.routes.save(activity, named: row.title)
    }

    private func rename(_ name: String?) {
        let id = row.id
        Task {
            await book.write { try $0.rename(activity: id, to: name?.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if let now = await book.read({ try $0.row(ofActivity: id) }) ?? nil { row = now }
        }
    }

    private func delete() async {
        let id = row.id
        await book.write { try $0.remove(activity: id) }
        dismiss()
    }

    /// The finger is at a place along the way, or has left. A click for every bit of it, a harder one at every whole
    /// mile or kilometre.
    private func hold(_ share: Double?) {
        guard let share else { return isHeld = false }
        defer { (hand, isHeld) = (share, true) }
        guard isHeld else {
            clicks = .night
            return Clicker.shared.wake()
        }
        // As far apart under the finger as those of a night of eight hours.
        let step: Click? = clicks.move(from: hand * 480, to: share * 480, within: 0...480,
                                       at: ProcessInfo.processInfo.systemUptime)
        let each = (page?.metres ?? 0) / (book.words.isImperial ? 1609.344 : 1000)
        if step == .end {
            Clicker.shared.play(.end)
        } else if each > 0, Int(hand * each) != Int(share * each) {
            Clicker.shared.play(.mark)
        } else if let step {
            Clicker.shared.play(step)
        }
    }

    private func tap(_ share: Double) {
        (hand, isHeld) = (share, true)
        touches += 1
    }

    private var times: String {
        let words = book.words
        return "\(words.day(row.day, today: book.today)), \(words.time(row.start)) to \(words.time(row.end))"
    }

    private func ring(_ page: ActivityPage, _ layout: ActivityLayout) -> some View {
        let moment = page.moment(at: hand), angle = layout.angle(hand), window = layout.size * 0.145
        return ZStack {
            ActivityBars(bars: bars, layout: layout)
            if page.hasRoute {
                RouteMap(id: row.id, route: page.route, dot: isHeld ? moment?.place : page.route.first, size: layout.map,
                         isNear: isHeld && !reducesMotion)
                    .animation(.page, value: isHeld)
            } else {
                HeartInRing(row: row)
            }
            Capsule().fill(Color.ink).frame(width: 3, height: layout.depth + 18)
                .offset(y: -(layout.inner + layout.depth / 2 + 2)).rotationEffect(.radians(angle))
            if let heart = moment?.heart {
                ZStack {
                    Circle().fill(Color.ground).padding(-9)
                    Circle().fill(Color.raised)
                    VStack(spacing: 0) {
                        Text("\(heart)").font(.figure(29, .semibold)).tracking(-0.6).foregroundStyle(Color.heart)
                        Text("bpm").font(.system(size: 12)).foregroundStyle(Color.ink2)
                    }
                }
                .frame(width: window * 2, height: window * 2)
                .offset(x: layout.radius + 6 - window, y: -(layout.radius + 6 - window))
            }
        }
        .frame(width: layout.size, height: layout.size).contentShape(.circle)
        .gesture(Scrub(begins: { start, _ in Self.isOnBars(start, layout) },
                       move: { hold(layout.share($0)) }, end: { hold(nil) }))
        .onTapGesture { place in
            guard Self.isOnBars(place, layout) else { return }
            tap(layout.share(place))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Move along the activity").accessibilityValue(moment.map { spoken($0) } ?? "")
        .accessibilityAdjustableAction { direction in
            tap(min(max(hand + (direction == .increment ? 0.02 : -0.02), 0), 1))
        }
    }

    private static func isOnBars(_ place: CGPoint, _ layout: ActivityLayout) -> Bool {
        hypot(place.x - layout.radius, place.y - layout.radius) > 0.62 * layout.radius
    }

    private func spoken(_ moment: ActivityPage.Moment) -> String {
        [moment.distance.map(book.words.distance), moment.elevation.map(book.words.height),
         moment.heart.map { "heart \($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    // MARK: Below the ring

    private func figures(_ page: ActivityPage, _ moment: ActivityPage.Moment?) -> some View {
        let words = book.words, passed = moment.map { words.length($0.minute - row.start) } ?? words.length(row.length)
        var list: [(value: String, name: String)] = []
        if let whole = row.distance { list.append((words.distance(moment?.distance ?? whole), "Distance")) }
        if page.hasRoute {
            if let elevation = moment?.elevation { list.append((words.height(elevation), "Elevation")) }
            else if moment == nil, let climb = row.climb { list.append((words.height(Double(climb)), "Climb")) }
            list.append((passed, "Time"))
        } else {
            list.append((passed, "Time"))
            if let heart = moment?.heart { list.append(("\(heart)", "Heart rate")) }
            else if let highest = row.highestHeart, moment == nil { list.append(("\(highest)", "Max heart rate")) }
            if list.count < 3, let calories = row.calories { list.append((words.number(Double(calories)), "Calories")) }
        }
        return HStack(alignment: .top, spacing: 8) {
            ForEach(list, id: \.name) { figure in
                VStack(spacing: 2) {
                    Text(figure.value).font(.head(24, like: .title2)).foregroundStyle(Color.ink).tracking(-0.3)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(figure.name).font(.subheadline).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
        }
        .titleSize()
    }
}

/// How long each effort lasted, as one bar and its key.
private struct Zones: View {
    var zones: [Effort: Double]
    var words: Words

    var body: some View {
        let whole = max(zones.values.reduce(0, +), 1), efforts = Effort.allCases.filter { (zones[$0] ?? 0) >= 0.5 }
        VStack(spacing: 14) {
            SectionTitle("Heart rate zones").padding(.bottom, -14)
            GeometryReader { space in
                let free = space.size.width - Double(max(efforts.count - 1, 0)) * 3
                HStack(spacing: 3) {
                    ForEach(efforts, id: \.self) { effort in
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(effort.color)
                            .frame(width: max((zones[effort] ?? 0) / whole * free, 1))
                    }
                }
            }
            .frame(height: 16).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 12) { key(efforts) }
                    .frame(minWidth: 320)
                VStack(spacing: 12) { key(efforts) }
            }
        }
    }

    private func key(_ efforts: [Effort]) -> some View {
        ForEach(efforts, id: \.self) { effort in
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3.5).fill(effort.color).frame(width: 10, height: 10)
                Text(effort.title).foregroundStyle(Color.ink2)
                Spacer(minLength: 4)
                Text(words.length(zones[effort] ?? 0)).fontWeight(.semibold).foregroundStyle(Color.ink).monospacedDigit()
            }
            .font(.subheadline).lineLimit(1).accessibilityElement(children: .combine)
        }
    }
}
