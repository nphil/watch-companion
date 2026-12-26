import ScreenData
import SwiftUI
import WatchStore

/// The week in seven circles, one activity as its ring, and the earlier ones.
struct ActivitiesView: View {
    var book: Book
    @State private var rows: [ActivityRow]?
    @State private var held = Holdings()
    @State private var chosen: String?
    @State private var hero: ActivityPage?
    @State private var path = NavigationPath()
    @State private var training: TrainingPage?
    @State private var answer: String?
    @Namespace private var zoom
    @Namespace private var listZoom

    private enum Place: Hashable {
        case trends, training, routes, workouts, log, records
        case route(String), workout(String)
        /// An activity opened from a list page, growing out of `source`.
        case activity(ActivityRow, source: String)
    }

    /// The ring is read again for another activity, and when its data changed: a new name stays the same choice.
    private struct Ringed: Equatable {
        var id: String?
        var edition: Book.Edition
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { space in
                let size = min(space.size.width - 32, 0.4 * (space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom))
                ScrollView {
                    LazyVStack(spacing: 0) {
                        head.padding(.bottom, 16)
                        if let rows {
                            if rows.isEmpty {
                                Card { trends; shelves }
                                Text("No activities").font(.head(20)).foregroundStyle(Color.ink2).padding(.top, 180)
                            } else {
                                WeekOfEffort(rows: rows, today: book.today, words: book.words, chosen: $chosen)
                                if let hero { ring(hero, size).padding(.top, 26) }
                                links.padding(.top, 20)
                                earlier(rows)
                                allActivities.padding(.top, 20)
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 44).padding(.bottom, 24)
                }
                .fadesUnderBar()
                .refreshable { answer = await book.sync().words }
            }
            .background { Ground() }
            .modifier(Answer(text: $answer))
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Place.self) { destination($0) }
            .navigationDestination(for: ActivityRow.self) { row in
                ActivityView(book: book, row: row, known: hero?.row.id == row.id ? hero : nil)
                    .navigationTransition(.zoom(sourceID: row.id, in: zoom))
            }
        }
        .task(id: book.edition) { await load() }
        .task(id: Ringed(id: chosen, edition: book.edition)) { await show() }
        .settles("acts", "activity", when: isDrawn)
        .onChange(of: book.routes.request, initial: true) { follow() }
        .onChange(of: book.workouts.request, initial: true) { followWorkouts() }
        .sensoryFeedback(.selection, trigger: chosen) { old, _ in old != nil }
    }

    private var head: some View {
        // Beside "Trails", once some activity has a line: the map of everywhere walked.
        WaysEntry(book: book) { ways in
            let title = PageTitle("Activities").layoutPriority(1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { title.fixedSize(); Spacer(minLength: 0); ways; trails }
                VStack(alignment: .leading, spacing: 8) { title; HStack(spacing: 8) { ways; trails } }
            }
        }
    }

    private var trails: some View {
        Button { book.findTrails() } label: {
            HStack(spacing: 7) {
                Image(systemName: "signpost.right.and.left").font(.system(size: 15, weight: .semibold))
                Text("Trails").lineLimit(1)
            }
            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink)
            .padding(.horizontal, 16).frame(minHeight: 44).background(Color.raised, in: .capsule)
        }
        .buttonStyle(PressStyle()).accessibilityLabel("Find trails")
    }

    private var hasData: Bool { held.activities + held.days + held.nights > 0 }

    @ViewBuilder
    private var trends: some View {
        if hasData { shelfRow(.trends, "chart.line.uptrend.xyaxis", "Trends", 0) }
    }

    /// The rows that lead to what is made for the watch.
    @ViewBuilder
    private var shelves: some View {
        if hasData { shelfRow(.records, "trophy", "Records", 0) }
        shelfRow(.routes, "point.topleft.down.to.point.bottomright.curvepath", "Routes", book.routes.items?.count ?? 0)
        shelfRow(.workouts, "chart.bar", "Workouts", book.workouts.items?.count ?? 0)
    }

    private func shelfRow(_ place: Place, _ symbol: String, _ title: String, _ count: Int) -> some View {
        Button { path.append(place) } label: {
            Row(symbol, title, count > 0 ? "\(count)" : "", isLink: true)
        }
        .buttonStyle(PressStyle())
    }

    private var links: some View {
        Card {
            trends
            if let training {
                let (title, value) = training.headline(book.words)
                Button { path.append(Place.training) } label: {
                    Row("gauge.with.needle", title, value, isLink: true)
                }
                .buttonStyle(PressStyle())
            }
            shelves
        }
    }

    @ViewBuilder
    private func destination(_ place: Place) -> some View {
        switch place {
        case .trends: TrendsView(book: book) { path.append($0) }
        case .training: TrainingView(book: book)
        case .log:
            ActivityLogView(book: book, zoom: listZoom) { path.append(Place.activity($0, source: $0.id)) }
        case .records: RecordsView(book: book, zoom: listZoom, open: { path.append(Place.activity($0, source: $1)) })
        case .activity(let row, let source):
            ActivityView(book: book, row: row, known: nil).navigationTransition(.zoom(sourceID: source, in: listZoom))
        case .routes: RoutesView(book: book) { path.append(Place.route($0)) }
        case .route(let id): RouteView(book: book, id: id)
        case .workouts: WorkoutsView(book: book) { path.append(Place.workout($0)) }
        case .workout(let id): WorkoutView(book: book, id: id)
        }
    }

    /// A file was opened, an activity saved as a route, or a new workout made.
    private func follow() {
        guard let request = book.routes.request else { return }
        book.routes.request = nil
        go(to: .routes) { if case .item(let id) = request { .route(id) } else { nil } }
    }

    private func followWorkouts() {
        guard let request = book.workouts.request else { return }
        book.workouts.request = nil
        go(to: .workouts) { if case .item(let id) = request { .workout(id) } else { nil } }
    }

    /// To a list, or with a page of it to that one.
    private func go(to list: Place, page: () -> Place?) {
        guard let page = page() else { return path = NavigationPath([list]) }
        if path.isEmpty { path.append(list) }
        path.append(page)
    }

    /// The week and the chosen activity's ring are there, or it is known that there are none.
    private var isDrawn: Bool { hero != nil || rows?.isEmpty == true }

    private func load() async {
        let now = book.now
        training = await book.read { try $0.training(now: now) } ?? nil
        held = await book.read { try $0.held() } ?? Holdings()
        rows = await book.read { try $0.activities(limit: 40) } ?? []
        guard let rows, !rows.isEmpty else { return chosen = nil }
        if chosen == nil || !rows.contains(where: { $0.id == chosen }) {
            // The harder one of the newest day.
            chosen = rows.filter { $0.day == rows[0].day }.max { $0.effort < $1.effort }?.id
        }
        switch Show.asked.page {
        case "hike", "trip", "tripheld", "tripheart", "tripsatellite", "tripbreak": if path.isEmpty, let row = rows.first(where: { $0.doing == .hiking }) { path.append(row) }
        case "run": if path.isEmpty, let row = rows.first(where: { $0.doing == .running }) { path.append(row) }
        case "log", "logheld", "logsearch": if path.isEmpty { path.append(Place.log) }
        case "trends", "trendsheld", "trendsopen": if path.isEmpty { path.append(Place.trends) }
        case "records": if path.isEmpty { path.append(Place.records) }
        default: break
        }
    }

    private func show() async {
        guard let id = chosen else { return hero = nil }
        let found = await book.read { try $0.activity(id) } ?? nil
        guard !Task.isCancelled else { return }
        withAnimation(hero == nil ? nil : .settle) { hero = found }
    }

    private func ring(_ page: ActivityPage, _ size: Double) -> some View {
        let layout = ActivityLayout.hero(size, hasRoute: page.hasRoute), words = book.words, row = page.row
        return Button { path.append(row) } label: {
            VStack(spacing: 6) {
                ZStack {
                    ActivityBars(bars: page.bars(layout.count), layout: layout)
                    if page.hasRoute {
                        RouteMap(id: row.id, route: page.route, dot: page.route.first, size: layout.map)
                    } else {
                        HeartInRing(row: row)
                    }
                }
                .matchedTransitionSource(id: row.id, in: zoom) { $0.clipShape(RoundedRectangle(cornerRadius: size / 2)) }
                Text(row.title).font(.head(27, like: .title)).tracking(-0.5).foregroundStyle(Color.ink).titleSize()
                    .multilineTextAlignment(.center).padding(.top, 12)
                Text([words.day(row.day, today: book.today), row.distance.map(words.distance), words.length(row.length)]
                    .compactMap(\.self).joined(separator: ", ")).foregroundStyle(Color.ink2)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).id(row.id).transition(.opacity)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private var allActivities: some View {
        Card {
            Button { path.append(Place.log) } label: {
                Row("list.bullet", "All activities", book.words.number(Double(held.activities)), isLink: true)
            }
            .buttonStyle(PressStyle())
        }
    }

    @ViewBuilder
    private func earlier(_ rows: [ActivityRow]) -> some View {
        let rest: [ActivityRow] = Array(rows.lazy.filter { $0.id != hero?.row.id }.prefix(10))
        if !rest.isEmpty {
            SectionTitle("Earlier")
            ForEach(rest) { row in
                Button { path.append(row) } label: { EarlierRow(row: row, words: book.words, today: book.today) }
                    .buttonStyle(PressStyle())
                    .matchedTransitionSource(id: row.id, in: zoom)
                if row.id != rest.last?.id { Hairline().padding(.leading, 54) }
            }
        }
    }
}

extension ActivityRow {
    var title: String { name ?? doing.title }
}

/// Without a route the average heart rate stands in the ring.
struct HeartInRing: View {
    var row: ActivityRow
    var heart: Int?

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: row.doing.symbol).font(.system(size: 24)).foregroundStyle(Color.accent).padding(.bottom, 6)
            if let value = heart ?? row.averageHeart {
                Text("\(value)").font(.figure(39)).tracking(-1.1).foregroundStyle(Color.ink)
                Text(heart == nil ? "avg bpm" : "bpm").font(.system(size: 15)).foregroundStyle(Color.ink2)
            }
        }
    }
}

private struct WeekOfEffort: View {
    var rows: [ActivityRow]
    var today: Int
    var words: Words
    @Binding var chosen: String?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(today - 6...today, id: \.self) { day in
                let hardest = rows.filter { $0.day == day }.max { $0.effort < $1.effort }
                let isChosen = hardest != nil && rows.contains { $0.id == chosen && $0.day == day }
                Button { if let hardest { chosen = hardest.id } } label: {
                    VStack(spacing: 8) {
                        Group {
                            if let hardest {
                                let size = 16 + hardest.effort.squareRoot() * 28
                                Circle().fill(isChosen ? Color.accent : .quiet).frame(width: size, height: size)
                            } else {
                                Circle().fill(Color.ink3).frame(width: 6, height: 6)
                            }
                        }
                        .frame(height: 46)
                        Text(words.shortWeekday(day)).font(.system(size: 13, weight: isChosen ? .semibold : .regular))
                            .foregroundStyle(isChosen ? Color.ink : .ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).disabled(hardest == nil)
                .accessibilityLabel(words.weekday(day)).accessibilityValue(hardest?.title ?? "")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .animation(.settle, value: chosen).fixedPlaceSize()
    }
}

struct EarlierRow: View {
    var row: ActivityRow
    var words: Words
    var today: Int

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: row.doing.symbol).font(.system(size: 18)).foregroundStyle(Color.accent)
                .frame(width: 40, height: 40).background(Color.raised, in: .rect(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).foregroundStyle(Color.ink)
                Text(words.day(row.day, today: today)).font(.subheadline).foregroundStyle(Color.ink2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.distance.map(words.distance) ?? words.length(row.length)).fontWeight(.semibold).foregroundStyle(Color.ink)
                if let second = row.distance == nil ? row.averageHeart.map({ "\($0) bpm" }) : words.length(row.length) {
                    Text(second).font(.subheadline).foregroundStyle(Color.ink2)
                }
            }
            .monospacedDigit()
        }
        .padding(.vertical, 12).frame(minHeight: 64).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
