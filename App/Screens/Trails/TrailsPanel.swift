import AppCore
import MapKit
import ScreenData
import SwiftUI
import Trails

/// The panel over the map: a field for a place, the trails found, and the page of the one looked at.
struct TrailsPanel: View {
    var book: Book
    @Binding var stop: PresentationDetent

    private enum Page: Hashable { case trail(TrailVisit), drawing, activity(ActivityRow) }

    /// The page that is open. That of a trail keeps its own visit until it is out of sight.
    @State private var pages: [Page] = []
    @State private var search = PlaceSearch()
    @State private var text = ""
    @State private var answer: String?
    @State private var isUp = false
    @FocusState private var isTyping: Bool

    private var model: TrailsModel { book.trails }

    var body: some View {
        NavigationStack(path: $pages) {
            VStack(spacing: 0) {
                field
                if isTyping { places } else { TrailsList(book: book, open: open) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .containerBackground(.clear, for: .navigation)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .trail(let visit): TrailPage(book: book, visit: visit, open: openWalk)
                case .drawing: DrawPage(book: book, drawing: model.drawing)
                case .activity(let row): ActivityView(book: book, row: row, known: nil)
                }
            }
        }
        .modifier(Answer(text: $answer))
        .onChange(of: wanted) { follow() }
        .onChange(of: pages) { if pages.isEmpty { (model.visit, model.isDrawing) = (nil, false) } }
        // A page that is asked for while the panel still comes up would be lost.
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            isUp = true
            follow()
        }
        .onChange(of: isTyping) { if isTyping { stop = .large } }
        .onChange(of: text) { if isTyping { search.type(placeTyped, near: model.seen) } }
        .onChange(of: model.placeName, initial: true) { if !isTyping { text = model.placeName ?? "" } }
        .settles("trails", "trailsall", "trailslow", when: model.phase == .done)
        .settles("trailsloops", when: model.phase == .done && model.filter.onlyLoops && !model.isFindingRounds)
        .settles("trailseasy", when: model.phase == .done && model.grade != nil && !model.isMeasuring)
        .settles("trailswish", when: isTyping && !text.isEmpty)
        .settles("trailsearching", when: model.phase == .searching(0.45))
        .settles("trailsoff", "trailsrefused", when: hasFailed)
        .task(id: model.phase) { showAsked() }
        // Which of them were walked, once they are all there, and again after new activities.
        .task(id: model.phase == .done ? Optional(book.edition) : nil) {
            guard model.phase == .done, let walks = await book.read({ try $0.walks() }) else { return }
            await model.match(book.isSample ? walks + SampleTrails.walks(like: walks) : walks)
        }
    }

    private var wanted: Page? { model.isDrawing ? .drawing : model.visit.map(Page.trail) }

    /// To the page of the trail looked at or of the drawing, or back to the list.
    private func follow() {
        guard isUp, pages.last != wanted else { return }
        pages = wanted.map { [$0] } ?? []
    }

    private var hasFailed: Bool {
        if case .failed = model.phase { return true }
        return false
    }

    private func open(_ trail: Trail) {
        stop = .trailsMiddle
        model.look(at: trail)
    }

    /// The activity that walked the trail looked at, over its page.
    private func openWalk(_ row: ActivityRow) {
        stop = .large
        pages.append(.activity(row))
    }

    // MARK: Places

    /// What was typed is more than a place.
    private var wish: TrailWish? { TrailWish(text, isImperial: book.words.isImperial) }

    /// A wish that names no place may still be a name: "long lake".
    private var placeTyped: String {
        switch wish?.place {
        case .named(let name): name
        case .nearby: ""
        case .shown, nil: text
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.ink2).accessibilityHidden(true)
                TextField("Place or hike", text: $text)
                    .foregroundStyle(Color.ink).focused($isTyping).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit { if wish == nil, let first = search.found.first { choose(first) } else { plan() } }
                if !text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill", action: clear).labelStyle(.iconOnly)
                        .foregroundStyle(Color.ink3).frame(width: 32, height: 44)
                }
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 48)
            .background(Color.ink.opacity(0.07), in: .capsule)
            if isTyping {
                Button("Cancel", action: cancel).foregroundStyle(Color.ink).frame(minHeight: 44)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(.settle, value: isTyping)
        .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 12)
    }

    private var places: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let wish {
                    Button(action: plan) {
                        PlaceRow(title: wish.title(book.words), detail: wish.placeTitle, symbol: "figure.hiking", tint: .accent)
                    }
                    .buttonStyle(PressStyle())
                    Hairline().padding(.leading, 54)
                }
                ForEach(search.found, id: \.self) { place in
                    Button { choose(place) } label: { PlaceRow(title: place.title, detail: place.subtitle) }
                        .buttonStyle(PressStyle())
                    Hairline().padding(.leading, 54)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func clear() {
        text = ""
        search.type("", near: nil)
    }

    private func cancel() {
        clear()
        text = model.placeName ?? ""
        isTyping = false
        stop = .trailsMiddle
    }

    /// Looks for what was typed, whatever it asks for.
    private func plan() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        isTyping = false
        stop = .trailsMiddle
        if !words.isEmpty { model.plan(words, isImperial: book.words.isImperial) }
        text = model.placeName ?? ""
    }

    private func choose(_ place: MKLocalSearchCompletion) {
        let words = text
        text = place.title
        isTyping = false
        stop = .trailsMiddle
        Task {
            if let found = await search.place(place) {
                return model.plan(words, isImperial: book.words.isImperial, at: (found, place.title))
            }
            answer = "No connection"
            text = model.placeName ?? ""
        }
    }

    /// For the pictures: the page of one of the made-up trails.
    private func showAsked() {
        guard model.phase == .done, model.visit == nil, let page: String = Show.asked.page else { return }
        if ["trail", "trailheld", "trailsaved", "trailweather"].contains(page), let first = model.rows.first?.trail { open(first) }
        if page == "trailweather" { stop = .large }
        if page == "trailsall" { stop = .large }
        if page == "trailsloops" { model.filter.onlyLoops = true }
        if page == "trailseasy", model.grade == nil { model.plan("easy trails under 4 miles near me", isImperial: true) }
        if page == "trailswish" { (text, isTyping) = ("easy loop under 5 miles near Bear Lake", true) }
        if page == "trailslow" { stop = .trailsLow }
    }
}

private struct PlaceRow: View {
    var title: String
    var detail: String
    var symbol = "mappin"
    var tint = Color.ink2

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.ink)
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Color.ink2) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10).frame(minHeight: 60).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The trails found, the nearest first, or why there are none.
private struct TrailsList: View {
    var book: Book
    var open: (Trail) -> Void
    @Environment(\.openURL) private var openURL

    private var model: TrailsModel { book.trails }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                switch model.phase {
                case .idle: again("Near me", model.searchNearby)
                case .locating, .searching: ProgressView().padding(.top, 72)
                case .failed(let failure): failed(failure)
                case .done where model.list.rows.isEmpty: note("No trails here")
                case .done: found
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            // Round trips join the loops when they are found.
            .animation(.smooth(duration: 0.35), value: model.isFindingRounds)
            .animation(.smooth(duration: 0.35), value: model.isMeasuring)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private var found: some View {
        // Below the edge of the lowest stop, which shows the field alone.
        TrailFilters(model: model, words: book.words).padding(.top, 6).padding(.bottom, 4)
        if model.rows.isEmpty {
            if model.isFindingRounds || model.isMeasuring {
                ProgressView().padding(.top, 72)
            } else if model.lacksHeights {
                note("No answer")
                again("Try again", model.measureAll)
            } else {
                note("No results")
            }
        }
        ForEach(model.rows) { row in
            Button { open(row.trail) } label: {
                TrailRow(row: row, profile: model.usual(row.trail), isSaved: book.routes.isSaved(row.trail),
                         isWalked: model.isWalked(row.trail), words: book.words)
            }
            .buttonStyle(PressStyle())
            .task { await model.measure(row.trail) }
            if row.id != model.rows.last?.id { Hairline().padding(.leading, 66) }
        }
        TrailCredits()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.head(20)).foregroundStyle(Color.ink2).padding(.top, 64)
    }

    @ViewBuilder
    private func failed(_ failure: AroundFailure) -> some View {
        switch failure {
        case .notAllowed:
            note(failure.words)
            again("Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
        case .noData: note("No trails here")
        case .unknownPlace: note(failure.words)
        case .tooLarge: note("Zoom in")
        case .noPlace, .noConnection, .stopped, .other:
            note(failure == .noPlace ? "No location" : failure == .noConnection ? failure.words : "No answer")
            again("Try again", model.searchAgain)
        }
    }

    private func again(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).fontWeight(.semibold).foregroundStyle(Color.accent).frame(minHeight: 44).padding(.top, 8)
    }
}

/// Only what makes a difference among those that were found.
private struct TrailFilters: View {
    @Bindable var model: TrailsModel
    var words: Words

    /// Nil for a length somebody asked for in their own words.
    private var length: TrailLength? {
        guard let wanted = model.filter.length else { return .any }
        return TrailLength.allCases.first { $0.metres(words) == wanted }
    }

    private var lengthTitle: String {
        guard let wanted = model.filter.length else { return "Length" }
        return length?.title(words) ?? words.lengths(wanted)
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Length", selection: Binding { length } set: { model.filter.length = $0?.metres(words) }) {
                        ForEach(TrailLength.allCases) { Text($0.title(words)).tag(TrailLength?.some($0)) }
                    }
                } label: {
                    Chip(title: lengthTitle, isOn: model.filter.length != nil, hasMenu: true)
                }
                Menu {
                    Picker("Difficulty", selection: $model.grade) {
                        Text("Any difficulty").tag(TrailGrade?.none)
                        ForEach(TrailGrade.allCases, id: \.self) { Text($0.title).tag(TrailGrade?.some($0)) }
                    }
                } label: {
                    Chip(title: model.grade?.title ?? "Difficulty", isOn: model.grade != nil, hasMenu: true)
                }
                .accessibilityValue(model.isMeasuring ? "Searching" : "")
                Button { model.filter.onlyLoops.toggle() } label: {
                    // Its arrow turns while round trips over several trails are looked for.
                    Chip(title: "Loops", symbol: "arrow.trianglehead.clockwise", isOn: model.filter.onlyLoops,
                         isBusy: model.isFindingRounds)
                }
                .accessibilityAddTraits(model.filter.onlyLoops ? .isSelected : [])
                .accessibilityValue(model.isFindingRounds ? "Searching" : "")
                if model.list.hasTracks || model.filter.withTracks {
                    Button { model.filter.withTracks.toggle() } label: { Chip(title: "Dirt roads", isOn: model.filter.withTracks) }
                        .accessibilityAddTraits(model.filter.withTracks ? .isSelected : [])
                }
                if model.hasBothKinds || model.onlyUnwalked {
                    Button { model.onlyUnwalked.toggle() } label: { Chip(title: "Not walked", isOn: model.onlyUnwalked) }
                        .accessibilityAddTraits(model.onlyUnwalked ? .isSelected : [])
                }
            }
            .buttonStyle(PressStyle()).padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden).padding(.horizontal, -16)
        .sensoryFeedback(.selection, trigger: model.filter)
        .sensoryFeedback(.selection, trigger: model.grade)
        .sensoryFeedback(.selection, trigger: model.onlyUnwalked)
    }
}

struct Chip: View {
    var title: String
    var symbol: String?
    var isOn: Bool
    var hasMenu = false
    var isBusy = false

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .bold)).symbolEffect(.rotate, isActive: isBusy)
            }
            Text(title)
            if hasMenu { Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)) }
        }
        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(isOn ? Color.accentInk : Color.ink)
        .padding(.horizontal, 14).frame(minHeight: 36)
        .background(isOn ? Color.accent : Color.ink.opacity(0.07), in: .capsule)
        .padding(.vertical, 4).contentShape(.rect)
    }
}

/// One trail: its shape, its name, what it takes, and how far away it begins.
private struct TrailRow: View {
    var row: TrailList.Row
    var profile: TrailProfile?
    var isSaved: Bool
    var isWalked: Bool
    var words: Words
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 14) {
            LinePicture(places: row.trail.line)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.trail.name).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    marks
                }
                figures.font(.subheadline).foregroundStyle(Color.ink2).monospacedDigit()
            }
        }
        .padding(.vertical, 8).frame(minHeight: 68).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var marks: some View {
        HStack(spacing: 8) {
            if isWalked {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.ink2)
                    .accessibilityLabel("Walked")
            }
            if isSaved {
                Image(systemName: "bookmark.fill").font(.system(size: 12)).foregroundStyle(Color.accent)
                    .accessibilityLabel("Saved")
            }
            if let away: Double = row.away {
                HStack(spacing: 3) {
                    Image(systemName: "location.fill").font(.system(size: 10)).accessibilityLabel("Away")
                    Text(words.distance(away))
                }
                .font(.footnote).foregroundStyle(Color.ink2).monospacedDigit().lineLimit(1).fixedSize()
            }
        }
    }

    /// In one line, with large text in two.
    private var figures: some View {
        let lines = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
        return lines {
            HStack(spacing: 10) { length; climb }
            grade
        }
        .lineLimit(1).minimumScaleFactor(0.8).animation(.easeOut(duration: 0.25), value: profile == nil)
    }

    private var length: some View {
        HStack(spacing: 4) {
            Image(systemName: row.trail.sign).font(.system(size: 11, weight: .semibold)).accessibilityLabel(row.trail.way)
            Text(row.trail.length(words))
        }
    }

    @ViewBuilder
    private var climb: some View {
        if let profile {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.right").imageScale(.small).accessibilityLabel("Climb")
                Text(words.height(profile.up))
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var grade: some View {
        if let profile {
            HStack(spacing: 5) {
                Circle().fill(profile.grade.effort.color).frame(width: 8, height: 8)
                Text(profile.grade.title)
            }
            .transition(.opacity)
        }
    }
}

extension Trail {
    /// "5.2 mi", or "51.6+ mi" for one that goes on.
    func length(_ words: Words) -> String {
        let text = words.distance(usualMetres)
        return isOpenEnded ? text.replacing(" ", with: "+ ", maxReplacements: 1) : text
    }

    /// How its length is counted.
    var way: String { isLoop ? "Loop" : isUsuallyBothWays ? "There and back" : "One way" }
    var sign: String { isLoop ? "arrow.trianglehead.clockwise" : isUsuallyBothWays ? "arrow.left.and.right" : "arrow.right" }
}

/// Whose data it is: their licences ask for it. That of the heights is a long list, a touch away.
struct TrailCredits: View {
    @State private var isWhole = false

    var body: some View {
        Button { isWhole = true } label: {
            VStack(spacing: 2) {
                Text(TrailFinder.credits.prefix(2).joined(separator: "\n")).multilineTextAlignment(.center)
                Text("Map data").underline()
            }
            .font(.footnote).foregroundStyle(Color.ink3).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).padding(.top, 16)
        .alert("Map data", isPresented: $isWhole) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(TrailFinder.credits.joined(separator: "\n\n"))
        }
    }
}
