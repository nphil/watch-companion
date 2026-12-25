import ScreenData
import SwiftUI

/// The first page: the clock with the hours behind it, its three measures, and the rest of the day in a sheet.
struct TodayView: View {
    var book: Book
    /// A widget asked for the ring or for last night.
    @Binding var goal: Goal?
    @State private var model = TodayModel(clock: DisplayClock())
    @State private var lift = SheetLift()
    @State private var opened: DayPage?
    /// While a look is chosen the page shows the theme that was touched, light or dark.
    @State private var scheme: ColorScheme?
    @Environment(\.colorScheme) private var current

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                let safe = space.safeAreaInsets
                board(size: CGSize(width: space.size.width, height: space.size.height + safe.top + safe.bottom), top: safe.top,
                      bottom: safe.bottom)
                    .ignoresSafeArea()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $opened) { page in
                switch page {
                case .sleep: SleepView(book: book, day: Clock.day(of: model.time.told))
                case .training: TrainingView(book: book)
                }
            }
        }
        .environment(\.colorScheme, scheme ?? current)
        .sheet(isPresented: Bindable(book).isChoosingLook, onDismiss: { withAnimation { scheme = nil } }) {
            LookSheet(scheme: $scheme)
                .environment(\.colorScheme, scheme ?? current)
                .presentationDetents([.height(238)])
                .presentationBackgroundInteraction(.enabled)
                .presentationDragIndicator(.visible)
                .presentationBackground { Color.panel }
        }
        .task(id: book.edition) { await model.load(book) }
        .task(id: Clock.day(of: model.time.told)) { await model.reachBack(book) }
        .task { await open() }
        .task(id: goal) { await follow() }
    }

    private func follow() async {
        guard let goal, goal == .today || goal == .sleep else { return }
        while !model.isRead {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
        }
        // Both mean now, wherever the ring was left.
        if !model.time.isLive {
            model.time.go(to: book.now)
            while !model.time.isResting { try? await Task.sleep(for: .milliseconds(50)) }
        }
        opened = goal == .sleep ? .sleep : nil
        self.goal = nil
    }

    private func board(size: CGSize, top: CGFloat, bottom: CGFloat) -> some View {
        let place = ClockPlace(width: size.width, height: size.height, top: top)
        let buttons = place.bottom + 14
        let clock = CGRect(x: place.x - place.size / 2, y: place.y - place.size / 2, width: place.size, height: place.size)
        return ZStack(alignment: .top) {
            Ground(clock: clock, foot: buttons + 46 + 40)
            TodayHeader(book: book, model: model).padding(.leading, 16).padding(.trailing, place.window * 2 + 28).offset(y: top)
            ZStack(alignment: .top) {
                TimelineView(.everyMinute) { _ in
                    ClockView(model: model, size: place.size, words: book.words, now: book.now, isRunning: !book.isSample, news: news,
                              held: { book.isChoosingLook = true })
                }
                .overlay { RingSpeech(book: book, model: model, news: news).allowsHitTesting(false) }
                .position(x: place.x, y: place.y)
                ValueWindow(model: model, radius: place.window, words: book.words).position(x: place.windowX, y: place.windowY)
                MeasureButtons(model: model).offset(y: buttons)
            }
            .modifier(BehindSheet(lift: lift))
            DaySheet(book: book, model: model, lift: lift, opened: $opened, bottom: bottom)
                .frame(height: max(size.height - top - 56, 0))
                .modifier(Lifted(lift: lift, open: top + 56, closed: buttons + 46 + 16))
            LinearGradient(stops: BarFade.stops(.panel), startPoint: .top, endPoint: .bottom)
                .frame(height: bottom + 44).frame(maxHeight: .infinity, alignment: .bottom).allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }

    /// What there is to say about the newest reading.
    private var news: String? {
        guard model.time.isLive else { return nil }
        if book.watch.isSyncing { return "Syncing" }
        guard model.ring.range != nil else { return book.watch.isConnecting ? "Connecting" : nil }
        let age = book.now - model.time.told
        return !book.watch.isConnected && age >= 15 ? book.words.ago(age) : nil
    }

    private func open() async {
        let asked = Show.asked
        guard asked.page != nil else { return }
        while !model.isRead { try? await Task.sleep(for: .milliseconds(50)) }
        switch asked.page {
        case "today":
            if let minute = asked.value { model.time.go(to: Double(Clock.day(of: book.now)) * 1440 + minute) }
            // The ring turns there.
            while !model.time.isResting { try? await Task.sleep(for: .milliseconds(50)) }
            Show.settled()
        case "up":
            lift.settle(open: true)
            Show.settled()
        case "sleep", "sleepnap", "sleepscore", "sleepstrips", "sleephrv", "sleepregular", "sleepmonth": opened = .sleep
        case "training": opened = .training
        case "look": book.isChoosingLook = true
        default: break
        }
    }
}

private struct TodayHeader: View {
    var book: Book
    var model: TodayModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let time = model.time, watch = book.watch
        HStack(spacing: 10) {
            Text(model.ring.range == nil ? book.words.day(book.today, today: book.today)
                : book.words.dated(Clock.day(of: time.told), today: book.today))
                .font(.system(.body, weight: .medium)).foregroundStyle(Color.ink).lineLimit(1)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            if book.isSample && Show.asked.sample == nil {
                Text("Sample").font(.body).foregroundStyle(Color.ink2)
            }
            if watch.isSyncing {
                SyncGlyph()
            } else if !watch.isConnected && !watch.isConnecting {
                Image(.watchOff).resizable().frame(width: 20, height: 20).foregroundStyle(Color.ink2)
                    .accessibilityLabel("Not connected")
            }
            // Beside the day: the clock's round window stands at the right.
            if model.ring.range != nil && !time.isLive {
                Button { time.go(to: time.range.upperBound) } label: {
                    Text(watch.isConnected ? "Now" : "Latest").font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(Look.shared.theme(scheme).sparkInk).padding(.horizontal, 16).frame(minHeight: 36)
                        .background(Color.spark, in: .capsule).padding(.vertical, 4).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(height: 52).fixedPlaceSize()
        .animation(.settle, value: time.isLive)
    }
}

/// The measures the bars can show.
private struct MeasureButtons: View {
    var model: TodayModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.measures, id: \.self) { measure in
                let isChosen = measure == model.measure
                Button { model.measure = measure } label: {
                    HStack(spacing: 7) {
                        Image(systemName: measure.symbol).foregroundStyle(measure.color).imageScale(.medium)
                        Text(measure.title).foregroundStyle(isChosen ? Color.ink : .ink2)
                    }
                    .font(.system(.subheadline, weight: .semibold))
                    .padding(.horizontal, 15).frame(minHeight: 46)
                    .background(isChosen ? Color.raised : .clear, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .animation(.settle, value: model.measure)
        .fixedPlaceSize()
    }
}

/// The ring for VoiceOver: one thing that can be moved, and what it says at rest.
private struct RingSpeech: View {
    var book: Book
    var model: TodayModel
    var news: String?

    var body: some View {
        let time = model.time
        Color.clear
            .accessibilityElement()
            .accessibilityLabel("Your day")
            .accessibilityValue(time.isResting ? said : "")
            .accessibilityAdjustableAction { time.go(to: time.told + ($0 == .increment ? 30 : -30)) }
            .accessibilityAction(named: "Back to now") { time.go(to: time.range.upperBound) }
            .accessibilityAction(named: "Day before") { time.go(to: time.told - 1440) }
            .accessibilityAction(named: "Day after") { time.go(to: time.told + 1440) }
    }

    private var said: String {
        guard model.ring.range != nil else { return "" }
        let t = model.time.told, day = book.words.dated(Clock.day(of: t), today: book.today)
        let value = model.value(book.words).map { "\(model.measure.rawValue) \($0)" }
        return [day, book.words.time(t), (model.fact ?? news)?.lowercased(), value].compactMap(\.self).joined(separator: ", ")
    }
}
