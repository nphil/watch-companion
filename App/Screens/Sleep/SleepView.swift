import ScreenData
import SwiftUI

/// One night, then what a person asks next about it. Everything follows the chosen night.
struct SleepView: View {
    var book: Book
    /// The day the first shown night ended on.
    var day: Int

    @State private var history = SleepHistory.empty
    /// How often the history was read: the cue to read the night again.
    @State private var reads = 0
    @State private var page: SleepPage?
    @State private var chosen: Int?
    /// The week on show, counted back from the one that ends today.
    @State private var week: Int?
    /// The moment under the finger.
    @State private var held: Double?
    @State private var clicks = Clicks.night
    @State private var touches = 0
    @State private var isPicking = false

    private struct Request: Equatable {
        var day: Int?
        var reads: Int
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                if let page { content(page).padding(.horizontal, 16).padding(.bottom, 24) }
            }
            .task(id: page != nil) { show(reader) }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Sleep").navigationBarTitleDisplayMode(.inline)
        .task(id: book.edition) { await load() }
        .task(id: Request(day: chosen, reads: reads)) { await loadNight() }
        .settles("sleep", "sleepnap", "sleepscore", "sleepstrips", "sleephrv", "sleepregular", "sleepmonth",
                 when: page != nil)
        .sensoryFeedback(.selection, trigger: chosen) { old, _ in old != nil }
        .sheet(isPresented: $isPicking) { picker }
        .task(id: touches) {
            guard touches > 0, (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            held = nil
        }
    }

    private func content(_ page: SleepPage) -> some View {
        VStack(spacing: 0) {
            head(page)
            if let night = page.night {
                chart(night)
                stages(night, page.usual)
            }
            SleepNaps(naps: page.naps, words: book.words)
            SleepWeeks(history: history, today: book.today, words: book.words, week: $week, chosen: $chosen,
                       pick: { isPicking = true })
            SleepNeedSection(page: page, words: book.words)
            if let night = page.night {
                SleepScoreSection(night: night).id("score")
                SleepThrough(night: night, words: book.words, held: held, move: { hold($0, in: night) },
                             end: { held = nil }, tap: { tap($0, in: night) })
                    .id("strips")
            }
            if let variability = page.variability {
                SleepVariabilitySection(variability: variability, day: page.day, today: book.today, words: book.words)
                    .id("hrv")
            }
            if let regularity = SleepRegularity(history, upTo: page.day) {
                SleepRegularitySection(regularity: regularity, today: book.today, words: book.words).id("regular")
            }
        }
    }

    /// The finger is at another moment: a click for every five minutes, a harder one where the stage changes.
    private func hold(_ minute: Double, in night: SleepNight) {
        defer { held = minute }
        guard let held else {
            clicks = .night
            return Clicker.shared.wake()
        }
        let step = clicks.move(from: held, to: minute, within: night.slept.start...night.slept.end,
                               at: ProcessInfo.processInfo.systemUptime)
        if step == .end {
            Clicker.shared.play(.end)
        } else if night.stage(at: held) != night.stage(at: minute) {
            Clicker.shared.play(.mark)
        } else if let step {
            Clicker.shared.play(step)
        }
    }

    private func tap(_ minute: Double, in night: SleepNight) {
        held = minute
        touches += 1
    }

    private func load() async {
        let today = book.today
        guard let read = await book.read({ try $0.sleepHistory() }) else { return }
        history = read
        if chosen == nil {
            let asked = Show.asked.page == "sleepnap" ? 1 : 0
            chosen = min(day, today) - asked
            week = max(today - min(day, today), 0) / 7
        }
        reads += 1
    }

    private func loadNight() async {
        guard let day = chosen, reads > 0 else { return }
        let history = history, isNewest = day == book.today
        let read = await book.read { pages in
            try pages.sleep(on: day, history: history, isNewest: isNewest) {
                try pages.ring(around: Double(day) * 1440, keeping: Ring(), isNew: true)
            }
        }
        guard !Task.isCancelled else { return }
        if page?.day != day { held = nil }
        page = read
    }

    /// For the pictures: the finger held, a part of the page, the month.
    private func show(_ reader: ScrollViewProxy) {
        guard let name = Show.asked.page, let night = page?.night else { return }
        if let value = Show.asked.value { held = night.slept.start + value }
        let part: String? = switch name {
        case "sleepscore": "score"
        case "sleepstrips": "strips"
        case "sleephrv": "hrv"
        case "sleepregular": "regular"
        default: nil
        }
        if let part { reader.scrollTo(part, anchor: .top) }
        if name == "sleepmonth" { isPicking = true }
    }

    private func head(_ page: SleepPage) -> some View {
        let words = book.words
        var title = words.dated(page.day, today: book.today), line = ""
        if let night = page.night {
            title = words.length(night.slept.asleep)
            let date = page.day == book.today ? nil : words.dated(page.day, today: book.today)
            line = [date, night.slept.score.map { "Score \($0)" }].compactMap(\.self).joined(separator: ", ")
            if line.isEmpty { line = words.dated(page.day, today: book.today) }
            if let held {
                title = night.stage(at: held)?.state ?? title
                let heart = night.value(.heart, at: held).map { "\(words.number($0)) bpm" }
                line = [words.time(held), heart].compactMap(\.self).joined(separator: ", ")
            }
        } else if let off = page.notWorn {
            (title, line) = ("Not worn", "\(words.time(off.lowerBound)) to \(words.time(off.upperBound))")
        }
        return VStack(alignment: .leading, spacing: 4) {
            PageTitle(title).lineLimit(1).minimumScaleFactor(0.8)
            Text(line.isEmpty ? " " : line).foregroundStyle(Color.ink2).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .padding(.top, 4)
    }

    private func chart(_ night: SleepNight) -> some View {
        let slept = night.slept, words = book.words
        return VStack(spacing: 12) {
            GeometryReader { space in
                let minute = { (x: CGFloat) in
                    slept.start + min(max(Double(x / space.size.width), 0), 1) * (slept.end - slept.start - 0.1)
                }
                NightGraph(night: slept, size: .page, held: held)
                    .contentShape(.rect)
                    .gesture(Scrub(move: { hold(minute($0.x), in: night) }, end: { held = nil }))
                    .onTapGesture { tap(minute($0.x), in: night) }
            }
            .frame(height: 140)
            HStack {
                Text(words.time(slept.start))
                Spacer()
                Text(words.time((slept.start + slept.end) / 2))
                Spacer()
                Text(words.time(slept.end))
            }
            .font(.footnote).foregroundStyle(Color.ink3).monospacedDigit()
        }
        .padding(.top, 24).fixedPlaceSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep").accessibilityValue("\(words.time(slept.start)) to \(words.time(slept.end))")
    }

    @ViewBuilder
    private func stages(_ night: SleepNight, _ usual: [SleepStage: Double]?) -> some View {
        if !night.slept.stages.isEmpty {
            VStack(spacing: 0) {
                ForEach([SleepStage.deep, .dreaming, .light, .awake], id: \.self) { stage in
                    StageRow(stage: stage, minutes: night.slept.minutes(stage), usual: usual?[stage], words: book.words)
                }
                if usual != nil {
                    HStack(spacing: 8) {
                        Capsule().fill(Color.ink).frame(width: 2, height: 14)
                        Text("usual").font(.footnote).foregroundStyle(Color.ink3)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing).accessibilityHidden(true)
                }
            }
            .padding(.top, 26)
        }
    }

    private var picker: some View {
        let first = history.first ?? book.today
        let date = Binding<Date>(
            get: { Date(timeIntervalSince1970: Double(chosen ?? book.today) * 86400 + 43200) },
            set: { picked in
                let day = Int((picked.timeIntervalSince1970 / 86400).rounded(.down))
                (chosen, week, isPicking) = (day, max(book.today - day, 0) / 7, false)
            })
        let range = Date(timeIntervalSince1970: Double(first) * 86400)
            ... Date(timeIntervalSince1970: Double(book.today) * 86400 + 86399)
        return ScrollView {
            DatePicker("Night", selection: date, in: range, displayedComponents: .date)
                .datePickerStyle(.graphical).tint(.accent)
                // Days are counted without a time zone, so the calendar must count them the same way.
                .environment(\.timeZone, .gmt)
                .padding(16)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct StageRow: View {
    var stage: SleepStage
    var minutes: Double
    var usual: Double?
    var words: Words
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4).fill(stage.color).frame(width: 12, height: 12)
            Text(stage.title).foregroundStyle(Color.ink).lineLimit(1)
                .frame(width: textSize.isAccessibilitySize ? nil : 88, alignment: .leading)
            if textSize.isAccessibilitySize { Spacer(minLength: 0) } else { bar }
            Text(words.length(minutes)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.ink).fixedSize()
                .frame(minWidth: 84, alignment: .trailing)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.title)
        .accessibilityValue(words.length(minutes) + (usual.map { ", usual \(words.length($0))" } ?? ""))
    }

    private var bar: some View {
        GeometryReader { space in
            let whole = 280.0
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(stage.color)
                    .frame(width: max(min(minutes / whole, 1) * space.size.width, 3), height: 10)
                if let usual {
                    Capsule().fill(Color.ink).frame(width: 2, height: 18)
                        .offset(x: min(usual / whole, 1) * space.size.width - 1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .animation(.settle, value: minutes)
    }
}
