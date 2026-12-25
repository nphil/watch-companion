import AppCore
import ScreenData
import SwiftUI
import Trails

/// The route somebody draws, in the panel under the map: what it takes so far, how it can end, its heights, and the button
/// that puts it on the watch.
struct DrawPage: View {
    var book: Book
    @Bindable var drawing: RouteDrawing

    private var saved: SavedRoute? { drawing.isKept ? book.routes.saved(as: drawing.key) : nil }
    private var name: String { drawing.name ?? drawing.trailName ?? "New route" }
    @State private var answer: String?

    var body: some View {
        ScrollView {
            if drawing.hasWay { drawn } else { hint }
        }
        .scrollBounceBehavior(.basedOnSize)
        .containerBackground(.clear, for: .navigation)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { title }
            actions
        }
        .modifier(Answer(text: $answer))
        .onChange(of: drawing.reply) { _, reply in say(reply) }
        .sensoryFeedback(.impact(weight: .light), trigger: drawing.places.count + drawing.ahead.count)
        .sensoryFeedback(.success, trigger: drawing.isClosed) { _, new in new }
        .sensoryFeedback(.success, trigger: saved?.id) { _, new in new != nil }
        // With the trails around it, after which it is named.
        .settles("draw", "drawloop", when: drawing.shape != nil && !drawing.isBusy && book.trails.phase == .done)
        .settles("drawstart", when: drawing.isEmpty)
        .task { showAsked() }
    }

    private var hint: some View {
        Text(drawing.isEmpty ? "Tap the start" : "Tap the next place").font(.head(20)).foregroundStyle(Color.ink2)
            .frame(maxWidth: .infinity).padding(.top, 34).contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: drawing.isEmpty)
    }

    private var drawn: some View {
        VStack(spacing: 0) {
            WayFigures(metres: drawing.metres, profile: drawing.shape?.profile, isWaiting: drawing.shape == nil,
                       shape: drawing.shape, held: drawing.held, words: book.words)
            endings.padding(.top, 14)
            if let shape = drawing.shape, shape.profile != nil {
                HeightChart(shape: shape, words: book.words, held: $drawing.held).padding(.top, 20)
            }
            // Many a gate only stops cars: said once there is a good part of it, and left to the person.
            if drawing.closed > 200 {
                Card { Row("exclamationmark.triangle", "Private or closed", book.words.distance(drawing.closed)) }.padding(.top, 16)
            }
            NameField(current: name, rename: rename).padding(.top, 18)
            WaySender(book: book, saved: saved, save: save).padding(.top, 16)
            if let start = drawing.places.first, let seconds: Double = drawing.shape?.profile?.seconds {
                WhenToGo(book: book, name: name, place: start, length: seconds, isNear: false)
            }
            TrailCredits()
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
    }

    // MARK: The bar

    private var title: some View {
        VStack(spacing: 1) {
            Text(saved?.name ?? "New route").font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
            if drawing.hasWay {
                HStack(spacing: 5) {
                    if let grade: TrailGrade = drawing.shape?.profile?.grade {
                        Circle().fill(grade.effort.color).frame(width: 8, height: 8)
                        Text("\(grade.title), \(kind)")
                    } else {
                        Text(kind.prefix(1).uppercased() + kind.dropFirst())
                    }
                }
                .font(.footnote).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .fixedPlaceSize().accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var kind: String { drawing.isThereAndBack ? "there and back" : drawing.isClosed ? "loop" : "one way" }

    private var actions: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo", systemImage: "arrow.uturn.backward", action: drawing.undo).disabled(drawing.isEmpty)
            Button(saved == nil ? "Save" : "Saved", systemImage: saved == nil ? "bookmark" : "bookmark.fill", action: toggleSaved)
                .disabled(!drawing.hasWay)
            Menu("More", systemImage: "ellipsis") {
                if drawing.hasWay { ShareRoute(file: RouteFile(name: name) { [drawing, name] in await drawing.route(named: name) }) }
                Button("Clear", systemImage: "trash", role: .destructive, action: drawing.clear)
            }
            .disabled(drawing.isEmpty)
        }
    }

    // MARK: How it ends

    private var endings: some View {
        HStack(spacing: 8) {
            ending("Loop", "arrow.trianglehead.clockwise", isOff: drawing.isClosed, drawing.close)
            ending("There and back", "arrow.left.and.right", isOff: drawing.isClosed || drawing.isBusy, drawing.turnBack)
            ending("Reverse", "arrow.uturn.left", isOff: drawing.isBusy, drawing.reverse)
        }
        .titleSize()
    }

    private func ending(_ title: String, _ symbol: String, isOff: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                Text(title).font(.system(.footnote, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 58)
            .background(Color.ink.opacity(0.07), in: .rect(cornerRadius: 18, style: .continuous))
            .opacity(isOff ? 0.4 : 1).animation(.easeOut(duration: 0.2), value: isOff)
        }
        .buttonStyle(PressStyle()).disabled(isOff)
    }

    // MARK: Saving

    private func rename(_ name: String) {
        drawing.name = name
        if let saved { book.routes.rename(saved.id, to: name) }
    }

    private func toggleSaved() {
        if let saved { book.routes.delete(saved.id) } else { Task { await save() } }
    }

    @discardableResult
    private func save() async -> String? { await drawing.keep(on: book.routes, named: name) }

    private func say(_ reply: RouteDrawing.Reply?) {
        guard let reply else { return }
        answer = switch reply {
        case .noOtherWay: "No other way back"
        case .failed(.tooLarge): "Too far, tap in between"
        case .failed(.noConnection): "No connection"
        case .failed: "No answer"
        }
        drawing.reply = nil
    }

    /// For the pictures: a way over the made-up trails.
    private func showAsked() {
        guard let page: String = Show.asked.page, ["draw", "drawloop"].contains(page), drawing.isEmpty else { return }
        for place in SampleTrails.touches { drawing.touch(place, reach: 40) }
        if page == "drawloop" { drawing.close() }
    }
}
