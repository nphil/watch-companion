import ScreenData
import SwiftUI

/// One night and the week it stands in. Everything follows the chosen night.
struct SleepView: View {
    var book: Book
    /// The day the first shown night ended on.
    var day: Int

    @State private var page: SleepPage?
    @State private var chosen: Int?
    /// The moment under the finger.
    @State private var held: Double?
    @State private var clicks = Clicks.night
    @State private var touches = 0

    var body: some View {
        ScrollView {
            if let page, let day = page.days.first(where: { $0.day == chosen }) {
                VStack(spacing: 0) {
                    head(day)
                    if let night = day.night {
                        chart(night)
                        stages(night, page.usual)
                    }
                    SectionTitle("Last 7 nights")
                    WeekOfNights(days: page.days, words: book.words, chosen: $chosen)
                    if let night = day.night { vitals(night) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Sleep").navigationBarTitleDisplayMode(.inline)
        .task(id: book.edition) { await load() }
        .settles("sleep", when: page != nil)
        .sensoryFeedback(.selection, trigger: chosen) { old, _ in old != nil }
        .task(id: touches) {
            guard touches > 0, (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            held = nil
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

    private func load() async {
        let day = min(day, book.today)
        page = await book.read { try $0.sleep(upTo: day, ring: $0.ring(around: Double(day) * 1440, keeping: Ring(), isNew: true)) }
        if chosen == nil { chosen = day }
    }

    private func head(_ day: SleepPage.Day) -> some View {
        let words = book.words
        var title = "Not worn", line = day.notWorn.map { "\(words.time($0.lowerBound)) to \(words.time($0.upperBound))" } ?? ""
        if let night = day.night {
            title = words.length(night.slept.asleep)
            line = night.slept.score.map { "Score \($0)" } ?? words.dated(day.day, today: book.today)
            if let held, let stage = night.stage(at: held) {
                title = stage.state
                line = [words.time(held), night.heart(at: held).map { "\($0) bpm" }].compactMap(\.self).joined(separator: ", ")
            }
        } else if day.notWorn == nil {
            (title, line) = (words.dated(day.day, today: book.today), "")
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
                Hypnogram(night: slept)
                    .overlay(alignment: .topLeading) {
                        if let held {
                            Capsule().fill(Color.ink).frame(width: 2)
                                .offset(x: (held - slept.start) / (slept.end - slept.start) * space.size.width - 1)
                        }
                    }
                    .contentShape(.rect)
                    .gesture(Scrub(move: { hold(minute($0.x), in: night) }, end: { held = nil }))
                    .onTapGesture { place in
                        held = minute(place.x)
                        touches += 1
                    }
            }
            .frame(height: 210)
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

    private func stages(_ night: SleepNight, _ usual: [SleepStage: Double]?) -> some View {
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

    @ViewBuilder
    private func vitals(_ night: SleepNight) -> some View {
        let words = book.words
        if night.lowestHeart != nil || night.variability != nil || night.breathing != nil || night.oxygen != nil {
            Card {
                if let value = night.lowestHeart { Row("heart", "Lowest heart rate", "\(value) bpm") }
                if let value = night.variability { Row("waveform.path.ecg", "HRV", "\(value) ms") }
                if let value = night.breathing { Row("lungs", "Breathing", "\(words.number(value, places: 1)) breaths/min") }
                if let value = night.oxygen { Row("drop", "Blood oxygen", "\(words.number(value))%") }
            }
            .padding(.top, 30)
        }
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

/// Seven nights from bedtime to waking, side by side.
private struct WeekOfNights: View {
    var days: [SleepPage.Day]
    var words: Words
    @Binding var chosen: Int?

    var body: some View {
        // Minutes from the midnight before waking.
        let starts = days.compactMap { day in day.night.map { $0.slept.start - Double(day.day) * 1440 } }
        let ends = days.compactMap { day in day.night.map { $0.slept.end - Double(day.day) * 1440 } }
        let from = min(starts.min() ?? 0, -120), to = max(ends.max() ?? 0, 480)
        let y = { (minute: Double) in (minute - from) / (to - from) * 168 }
        VStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                ForEach([0.0, 360], id: \.self) { minute in
                    HStack(spacing: 6) {
                        Hairline()
                        Text(words.hour(Int(minute) / 60)).font(.system(size: 13)).foregroundStyle(Color.ink3)
                            .frame(width: 42, alignment: .trailing)
                    }
                    .frame(height: 16).offset(y: y(minute) - 8)
                }
                HStack(spacing: 0) {
                    ForEach(days) { day in
                        let isChosen = day.day == chosen
                        Button { withAnimation(.settle) { chosen = day.day } } label: {
                            ZStack(alignment: .top) {
                                Color.clear
                                if let slept = day.night?.slept {
                                    let start = slept.start - Double(day.day) * 1440, end = slept.end - Double(day.day) * 1440
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(isChosen ? Color.stages[2] : .stages[1])
                                        .frame(maxWidth: 26).frame(height: max(y(end) - y(start), 18)).offset(y: y(start))
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(words.weekday(day.day))
                        .accessibilityValue(day.night.map { words.length($0.slept.asleep) } ?? (day.notWorn == nil ? "" : "Not worn"))
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
                .padding(.trailing, 48)
            }
            .frame(height: 168)
            HStack(spacing: 0) {
                ForEach(days) { day in
                    Text(words.shortWeekday(day.day)).font(.system(size: 13, weight: day.day == chosen ? .semibold : .regular))
                        .foregroundStyle(day.day == chosen ? Color.ink : .ink2).lineLimit(1).frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, 48).accessibilityHidden(true)
        }
    }
}
