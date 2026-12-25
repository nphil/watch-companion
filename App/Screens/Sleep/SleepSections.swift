import ScreenData
import SwiftUI
import WatchData

/// Did I get enough: the sleep of the day against what the watch wanted.
struct SleepNeedSection: View {
    var page: SleepPage
    var words: Words

    var body: some View {
        let hasNaps = !page.naps.isEmpty && page.night != nil
        VStack(spacing: 0) {
            if page.need != nil || page.debt != nil || page.nextNeed != nil || hasNaps {
                SectionTitle("Sleep need")
                if let need = page.need { amount(Double(need)) }
                if page.debt != nil || page.nextNeed != nil || page.usualNeed != nil || (hasNaps && page.need == nil) {
                    rows(hasNaps).padding(.top, page.need == nil ? 0 : 16)
                }
            }
        }
    }

    private func amount(_ need: Double) -> some View {
        let whole = max(need, page.asleep, 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(words.length(page.asleep)) of \(words.length(need))")
                .font(.head(24)).foregroundStyle(Color.ink).monospacedDigit()
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.raised)
                    Capsule().fill(SleepStage.light.color).frame(width: max(page.asleep / whole * space.size.width, 10))
                    Capsule().fill(Color.ink).frame(width: 3, height: 20).offset(x: need / whole * space.size.width - 3)
                }
            }
            .frame(height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep")
        .accessibilityValue("\(words.length(page.asleep)) of \(words.length(need))")
    }

    private func rows(_ hasNaps: Bool) -> some View {
        Card {
            if hasNaps, page.need == nil { Row("sum", "With naps", words.length(page.asleep)) }
            if let debt = page.debt { Row("hourglass", "Sleep debt", words.length(Double(debt))) }
            if let next = page.nextNeed { Row("moon.zzz", "Need tonight", words.length(Double(next))) }
            if let usual = page.usualNeed, usual != page.need { Row("calendar", "Usual need", words.length(Double(usual))) }
        }
    }
}

/// Why this score: its parts as the watch gives them.
struct SleepScoreSection: View {
    var night: SleepNight

    var body: some View {
        VStack(spacing: 0) {
            if !night.parts.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle("Score")
                    if let score = night.slept.score {
                        Text("\(score)").font(.head(20)).foregroundStyle(Color.ink).titleSize()
                            .padding(.top, 30).padding(.bottom, 12)
                    }
                }
                VStack(spacing: 14) {
                    ForEach(night.parts) { part in row(part) }
                }
            }
        }
    }

    private func row(_ part: SleepPart) -> some View {
        let name = title(part.kind)
        return VStack(spacing: 6) {
            HStack {
                Text(name).foregroundStyle(Color.ink)
                Spacer()
                Text("\(part.value)").fontWeight(.semibold).foregroundStyle(Color.ink).monospacedDigit()
            }
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.raised)
                    Capsule().fill(Color.quiet).frame(width: max(Double(part.value) / 100 * space.size.width, 6))
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name).accessibilityValue("\(part.value)")
    }

    private func title(_ kind: SleepPart.Kind) -> String {
        switch kind {
        case .duration: "Duration"
        case .deep: "Deep"
        case .rem: "REM"
        case .light: "Light"
        case .awake: "Awake"
        case .restlessness: "Restlessness"
        case .recovery: "Recovery"
        case .quality: "Quality"
        }
    }
}

/// Heart rate variability on the person's own band.
struct SleepVariabilitySection: View {
    var variability: SleepVariability
    var day: Int
    var today: Int
    var words: Words
    /// The night under the finger, counted from the oldest of the line.
    @State private var held: Int?

    var body: some View {
        let shown: Int? = held.flatMap { variability.line[$0] }
        let first = day - variability.line.count + 1
        VStack(spacing: 0) {
            SectionTitle("HRV")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(shown ?? variability.lastNight) ms").font(.head(24)).foregroundStyle(Color.ink)
                    Text(held.map { words.dated(first + $0, today: today) } ?? word).foregroundStyle(Color.ink2)
                }
                .monospacedDigit()
                if let week = variability.weekAverage {
                    Text("7-day average \(week) ms").foregroundStyle(Color.ink2).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            chart.frame(height: 96).padding(.top, 12).fixedPlaceSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("HRV")
        .accessibilityValue(spoken)
    }

    private var word: String {
        switch variability.status {
        case .balanced: "Balanced"
        case .unbalanced: "Unbalanced"
        case .low: "Low"
        case .poor: "Poor"
        case HRVStatus.none?, nil: ""
        }
    }

    private var spoken: String {
        let band = variability.band.map { "usual \($0.lowerBound) to \($0.upperBound)" } ?? ""
        let average = variability.weekAverage.map { "7-day average \($0)" } ?? ""
        return ["\(variability.lastNight) milliseconds", word, average, band].filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private var chart: some View {
        let values = variability.line.compactMap(\.self), band = variability.band
        let low = Double(min(values.min() ?? 0, band?.lowerBound ?? .max)) - 4
        let high = Double(max(values.max() ?? 0, band?.upperBound ?? 0)) + 4
        return GeometryReader { space in
            let step = space.size.width / Double(variability.line.count - 1)
            let y = { (value: Int) in space.size.height * (1 - (Double(value) - low) / max(high - low, 1)) }
            ZStack(alignment: .topLeading) {
                if let band {
                    Rectangle().fill(Color.energyFill.opacity(0.6))
                        .frame(height: y(band.lowerBound) - y(band.upperBound)).offset(y: y(band.upperBound))
                }
                Path { path in
                    var isDrawing = false
                    for (i, value) in variability.line.enumerated() {
                        guard let value else { continue }
                        let point = CGPoint(x: Double(i) * step, y: y(value))
                        if isDrawing { path.addLine(to: point) } else { path.move(to: point) }
                        isDrawing = true
                    }
                }
                .stroke(Color.energy, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                let marked = held ?? variability.line.count - 1
                if let value = variability.line[marked] {
                    Circle().fill(Color.ink).frame(width: 9, height: 9)
                        .offset(x: Double(marked) * step - 4.5, y: y(value) - 4.5)
                }
            }
            .contentShape(.rect)
            .gesture(Scrub(move: { hold($0.x / step) }, end: { held = nil }))
        }
    }

    private func hold(_ place: Double) {
        let index = min(max(Int(place.rounded()), 0), variability.line.count - 1)
        guard index != held, variability.line[index] != nil else { return }
        if held == nil { Clicker.shared.wake() } else { Clicker.shared.play(.step) }
        held = index
    }
}

/// How regular: the usual times, how far they wander, and the last fourteen nights on a clock.
struct SleepRegularitySection: View {
    var regularity: SleepRegularity
    var today: Int
    var words: Words
    @State private var held: Int?

    var body: some View {
        VStack(spacing: 0) {
            SectionTitle("Regularity")
            Card {
                Row("bed.double", "Bedtime", usual(regularity.bedtime, regularity.bedtimeSpread))
                Row("alarm", "Wake-up", usual(regularity.wake, regularity.wakeSpread))
            }
            Text(line).font(.footnote).foregroundStyle(Color.ink2).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16)
            chart.frame(height: 120).padding(.top, 8).fixedPlaceSize()
        }
        .accessibilityElement(children: .contain)
    }

    private func usual(_ minute: Double, _ spread: Int) -> String {
        "\(words.time(minute)) ±\(words.length(Double(spread)))"
    }

    private var line: String {
        guard let held, let slept = regularity.nights[held].slept else { return " " }
        let night = regularity.nights[held]
        return "\(words.dated(night.day, today: today)), \(words.time(slept.lowerBound)) to \(words.time(slept.upperBound))"
    }

    private var chart: some View {
        let slept = regularity.nights.compactMap(\.slept)
        let from = min(slept.map(\.lowerBound).min() ?? 0, regularity.bedtime) - 30
        let to = max(slept.map(\.upperBound).max() ?? 0, regularity.wake) + 30
        return GeometryReader { space in
            let column = space.size.width / Double(regularity.nights.count)
            let y = { (minute: Double) in (minute - from) / max(to - from, 1) * space.size.height }
            ZStack(alignment: .topLeading) {
                ForEach([regularity.bedtime, regularity.wake], id: \.self) { minute in
                    Hairline().offset(y: y(minute))
                }
                ForEach(Array(regularity.nights.enumerated()), id: \.element.id) { i, night in
                    if let span = night.slept {
                        Capsule().fill(held == i ? SleepStage.light.color : Color.quiet)
                            .frame(width: 8, height: max(y(span.upperBound) - y(span.lowerBound), 8))
                            .offset(x: Double(i) * column + column / 2 - 4, y: y(span.lowerBound))
                    }
                }
            }
            .contentShape(.rect)
            .gesture(Scrub(move: { hold($0.x / column) }, end: { held = nil }))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last \(regularity.nights.count) nights")
        .accessibilityValue(line)
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1 : -1
            var index = (held ?? regularity.nights.count - (step < 0 ? 0 : 1)) + step
            while regularity.nights.indices.contains(index), regularity.nights[index].slept == nil { index += step }
            if regularity.nights.indices.contains(index) { held = index }
        }
    }

    private func hold(_ place: Double) {
        let index = min(max(Int(place), 0), regularity.nights.count - 1)
        guard index != held, regularity.nights[index].slept != nil else { return }
        if held == nil { Clicker.shared.wake() } else { Clicker.shared.play(.step) }
        held = index
    }
}
