import ScreenData
import SwiftUI

/// Every mile or kilometre, or the laps: a bar each, longer for faster.
struct ActivitySplits: View {
    var page: ActivityPage
    var words: Words
    @State private var showsLaps = false
    @Environment(\.dynamicTypeSize) private var textSize

    private var hasBoth: Bool { !page.splits.isEmpty && !page.laps.isEmpty }
    private var isLaps: Bool { page.splits.isEmpty || hasBoth && showsLaps }
    private var rows: [Split] { isLaps ? page.laps : page.splits }

    var body: some View {
        VStack(spacing: 0) {
            SectionTitle(title)
            if hasBoth {
                Picker("Splits", selection: $showsLaps) {
                    Text(words.isImperial ? "Miles" : "Kilometres").tag(false)
                    Text("Laps").tag(true)
                }
                .pickerStyle(.segmented).padding(.bottom, 12)
            }
            table(rows, SplitBars(rows))
        }
    }

    private var title: String {
        if isLaps { return page.metres > 0 || page.row.distance != nil ? "Laps" : page.row.doing == .swimming ? "Lengths" : "Sets" }
        return "Splits"
    }

    /// Too large a text leaves no room for bars and columns side by side.
    private func table(_ rows: [Split], _ bars: SplitBars) -> some View {
        let isLarge = textSize.isAccessibilitySize
        let hasClimb = rows.contains { $0.climb != nil }, hasHeart = rows.contains { $0.heart != nil }
        return Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 10) {
            if !isLarge {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text(valueTitle).gridColumnAlignment(.leading)
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    if hasClimb { Text("Climb") }
                    if hasHeart { Text("Heart") }
                }
                .font(.caption).foregroundStyle(Color.ink3)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, split in
                let isFastest = bars.fastest == split.number
                GridRow {
                    Text(split.isPartial ? words.distance(split.metres ?? 0) : "\(split.number)").foregroundStyle(Color.ink2)
                    if isLarge {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(value(split)).fontWeight(isFastest ? .bold : .semibold)
                            Text(rest(split)).foregroundStyle(Color.ink2)
                        }
                        .gridColumnAlignment(.leading)
                    } else {
                        Text(value(split)).fontWeight(isFastest ? .bold : .semibold).gridColumnAlignment(.leading)
                        bar(bars.lengths[i], isFastest)
                        if hasClimb { Text(split.climb.map { words.height($0) } ?? "").foregroundStyle(Color.ink2) }
                        if hasHeart { Text(split.heart.map(String.init) ?? "").foregroundStyle(Color.ink2) }
                    }
                }
                .font(.subheadline).foregroundStyle(Color.ink).monospacedDigit().lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(split, isFastest))
            }
        }
        .padding(16).frame(maxWidth: .infinity).panel()
    }

    private func bar(_ length: Double, _ isFastest: Bool) -> some View {
        GeometryReader { space in
            Capsule().fill(isFastest ? Color.accent : Color.quiet).frame(width: space.size.width * length)
        }
        .frame(height: 10).frame(minWidth: 40)
    }

    private var valueTitle: String {
        if isLaps { return "Time" }
        return page.row.doing == .cycling ? "Speed" : "Pace"
    }

    /// Laps are timed; a mile is compared by its pace, which the last short one has too.
    private func value(_ split: Split) -> String {
        guard !isLaps, let speed = split.speed else { return words.stepTime(Int(split.seconds.rounded())) }
        return page.row.doing == .cycling ? words.speed(speed) : words.pace(speed)
    }

    private func rest(_ split: Split) -> String {
        [split.climb.map { words.height($0) }, split.heart.map { "\($0) bpm" }].compactMap(\.self).joined(separator: ", ")
    }

    private func spoken(_ split: Split, _ isFastest: Bool) -> String {
        let name = split.isPartial ? words.distance(split.metres ?? 0) : "\(isLaps ? title : "Split") \(split.number)"
        return [name, value(split), rest(split), isFastest ? "fastest" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
