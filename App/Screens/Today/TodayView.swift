import ScreenData
import SwiftUI

/// The first page: the day as a ring, its three measures, and the rest of the day in a sheet.
struct TodayView: View {
    var book: Book
    /// A widget asked for the ring or for last night.
    @Binding var goal: Goal?
    @State private var model = TodayModel(clock: DisplayClock())
    @State private var lift = SheetLift()
    @State private var opened: DayPage?

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                let safe = space.safeAreaInsets
                board(size: CGSize(width: space.size.width, height: space.size.height + safe.top + safe.bottom), top: safe.top,
                      bottom: safe.bottom)
                    .ignoresSafeArea()
            }
            .background(Color.ground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $opened) { page in
                switch page {
                case .sleep: SleepView(book: book, day: Clock.day(of: model.time.told))
                case .training: TrainingView(book: book)
                }
            }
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
        let layout = RingLayout(size: min(size.width - 24, 0.48 * size.height).rounded())
        let isSmall = size.height <= 700
        let buttons = top + 78 + layout.size
        return ZStack(alignment: .top) {
            Color.ground
            TodayHeader(book: book, model: model).padding(.horizontal, 16).offset(y: top)
            VStack(spacing: 18) {
                RingView(model: model, layout: layout, words: book.words, news: news, isSmall: isSmall)
                    .accessibilityElement(children: .contain)
                    .overlay { RingSpeech(book: book, model: model, news: news).allowsHitTesting(false) }
                MeasureButtons(model: model)
            }
            .frame(maxWidth: .infinity)
            .offset(y: top + 60)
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
        default: break
        }
    }
}

private struct TodayHeader: View {
    var book: Book
    var model: TodayModel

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
            Spacer(minLength: 0)
            if model.ring.range != nil && !time.isLive {
                Button { time.go(to: time.range.upperBound) } label: {
                    Text(watch.isConnected ? "Now" : "Latest").font(.system(.callout, weight: .semibold))
                        .foregroundStyle(Color.accentInk).padding(.horizontal, 18).frame(minHeight: 36)
                        .background(Color.accent, in: .capsule).padding(.vertical, 4).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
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
