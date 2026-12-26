import ScreenData
import SwiftUI

/// Everything the watch wrote down, in cards without headings.
struct ActivityFigures: View {
    var facts: ActivityFacts
    var doing: Doing
    var words: Words

    private struct Line: Identifiable {
        var symbol: String, title: String, value: String
        var id: String { title }
    }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array([way, body_, training].enumerated()), id: \.offset) { _, lines in
                if !lines.isEmpty {
                    Card {
                        ForEach(lines) { Row($0.symbol, $0.title, $0.value) }
                    }
                }
            }
        }
    }

    private var way: [Line] {
        var lines: [Line] = []
        func add(_ symbol: String, _ title: String, _ value: String?) {
            if let value { lines.append(Line(symbol: symbol, title: title, value: value)) }
        }
        let isDifferent = facts.moving.flatMap { moving in facts.whole.map { $0 - moving >= 60 } } ?? false
        if isDifferent {
            add("stopwatch", "Moving time", facts.moving.map { words.length($0 / 60) })
            add("clock", "Total time", facts.whole.map { words.length($0 / 60) })
        }
        add("arrow.up.right", "Climb", facts.climb.map { words.height(Double($0)) })
        add("arrow.down.right", "Descent", facts.descent.map { words.height(Double($0)) })
        add("mountain.2", "Highest point", facts.highest.map(words.height))
        add("arrow.down.to.line", "Lowest point", facts.lowest.map(words.height))
        add("chart.line.uptrend.xyaxis", "Longest climb",
            facts.longestClimb.map { "\(words.height($0.gain)) in \(words.distance($0.length))" })
        add("pause", "Breaks", facts.breaks.map { words.number(Double($0)) })
        add("figure.stand", "Stopped", facts.stopped.map { words.length($0 / 60) })
        let isPaced = [.running, .walking, .hiking].contains(doing)
        add("speedometer", isPaced ? "Avg pace" : "Avg speed",
            facts.averageSpeed.map { isPaced ? words.pace($0) : words.speed($0) })
        add("hare", isPaced ? "Best pace" : "Max speed",
            facts.bestSpeed.map { isPaced ? words.pace($0) : words.speed($0) })
        return lines
    }

    private var body_: [Line] {
        var lines: [Line] = []
        func add(_ symbol: String, _ title: String, _ value: String?) {
            if let value { lines.append(Line(symbol: symbol, title: title, value: value)) }
        }
        add("heart", "Avg heart rate", facts.averageHeart.map { "\($0) bpm" })
        add("heart.fill", "Max heart rate", facts.highestHeart.map { "\($0) bpm" })
        add("flame", "Calories", facts.calories.map { words.number(Double($0)) })
        let isOnFoot = [.running, .walking, .hiking].contains(doing)
        add("metronome", "Avg cadence", facts.cadence.map { "\($0 * (isOnFoot ? 2 : 1)) \(isOnFoot ? "spm" : "rpm")" })
        add("bolt", "Avg power", facts.power.map { "\($0) W" })
        add("thermometer.medium", "Temperature",
            facts.temperatures.map { words.temperatures(Double($0.lowerBound)...Double($0.upperBound)) })
        return lines
    }

    private var training: [Line] {
        var lines: [Line] = []
        func add(_ symbol: String, _ title: String, _ value: String?) {
            if let value { lines.append(Line(symbol: symbol, title: title, value: value)) }
        }
        add("lungs", "Aerobic effect", facts.aerobic.map { words.number($0, places: 1) })
        add("bolt.heart", "Anaerobic effect", facts.anaerobic.map { words.number($0, places: 1) })
        add("chart.bar", "Training load", facts.load.map { words.number($0) })
        if let before = facts.energyBefore, let after = facts.energyAfter { add("battery.50percent", "Energy", "\(before) to \(after)") }
        add("sun.max", "Solar", facts.solar.map { "\(words.number($0))%" })
        return lines
    }
}

/// The other times this way was walked.
struct SameWayCard: View {
    var history: WayHistory
    var today: Int
    var words: Words
    @State private var isOpen = false

    var body: some View {
        Card {
            Button { isOpen = true } label: {
                Row("arrow.triangle.2.circlepath", "Same way", "\(history.times.count) times", isLink: true)
            }
            .buttonStyle(PressStyle())
            Row("trophy", "Best time", words.length(history.best))
            Row("equal", "Usual time", words.length(history.usual))
        }
        .sheet(isPresented: $isOpen) { list }
    }

    private var list: some View {
        ScrollView {
            SectionTitle("Same way")
            Card(inset: 16) {
                ForEach(history.times) { time in
                    let isThis = time.id == history.current
                    HStack(spacing: 12) {
                        Text(words.longDate(time.day, today: today))
                        Spacer(minLength: 0)
                        Text(words.length(time.length)).fontWeight(.semibold)
                        Text(isThis ? "" : difference(time.length)).foregroundStyle(Color.ink2).frame(minWidth: 62, alignment: .trailing)
                    }
                    .font(.body).foregroundStyle(isThis ? Color.accent : Color.ink).monospacedDigit().lineLimit(1)
                    .minimumScaleFactor(0.7).padding(.horizontal, 16).frame(minHeight: 52)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.ground)
    }

    /// How much longer or shorter than the open one.
    private func difference(_ length: Double) -> String {
        let minutes = (length - history.own).rounded()
        if minutes == 0 { return "0 min" }
        return "\(minutes > 0 ? "+" : "\u{2212}")\(words.length(abs(minutes)))"
    }
}
