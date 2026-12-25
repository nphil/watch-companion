import ScreenData
import SwiftUI

/// All months side by side, with a dot for every measure that had left its lane then. A finger along them turns the whole
/// page back; it stays where the finger left it.
struct TrendStrip: View {
    var history: TrendHistory
    var words: Words
    var month: Int
    var turn: (Int) -> Void
    @State private var width: CGFloat = 343

    private var count: Int { history.months.count }

    var body: some View {
        let column: CGFloat = width / CGFloat(count)
        TrendDots(history: history, words: words)
            .background(alignment: .leading) {
                RoundedRectangle(cornerRadius: min(10, column / 2 + 2), style: .continuous).fill(Color.raised)
                    .overlay(RoundedRectangle(cornerRadius: min(10, column / 2 + 2), style: .continuous).strokeBorder(Color.edge))
                    .frame(width: column + 4).padding(.bottom, 17)
                    .offset(x: column * CGFloat(month) - 2)
            }
            .frame(height: 76)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(.rect)
            .gesture(Scrub(move: { move(to: $0.x) }, end: {}))
            .onTapGesture { move(to: $0.x) }
            .onAppear { Clicker.shared.wake() }
            .accessibilityElement()
            .accessibilityLabel("Month").accessibilityValue(spoken)
            .accessibilityAdjustableAction { move(toMonth: month + ($0 == .increment ? 1 : -1)) }
    }

    private var spoken: String {
        let changed: Int = history.changed[month].count
        return "\(words.title(of: month, in: history)), \(changed == 0 ? "all usual" : "\(changed) changed")"
    }

    private func move(to x: CGFloat) { move(toMonth: Int((x / max(width, 1) * CGFloat(count)).rounded(.down))) }

    /// A click for each month, a harder one at January.
    private func move(toMonth wanted: Int) {
        let next: Int = min(max(wanted, 0), count - 1)
        guard next != month else { return }
        turn(next)
        Clicker.shared.play(next == 0 || next == count - 1 ? .end : history.months[next].isJanuary ? .mark : .step)
    }
}

/// Drawn once: nothing in it changes with the finger.
private struct TrendDots: View {
    var history: TrendHistory
    var words: Words

    var body: some View {
        Canvas { context, size in
            let column: CGFloat = size.width / CGFloat(history.months.count)
            let radius: CGFloat = min(2.2, column * 0.42), foot: CGFloat = size.height - 25
            for (index, changed) in history.changed.enumerated() {
                let x: CGFloat = column * (CGFloat(index) + 0.5)
                if changed.isEmpty {
                    context.fill(Self.dot(x, foot, 1.3), with: .color(.faint))
                }
                // So many that they would leave the strip move closer together.
                let step: CGFloat = min(5.4, (foot - 6) / CGFloat(max(changed.count - 1, 1)))
                for (place, measure) in changed.enumerated() {
                    context.fill(Self.dot(x, foot - CGFloat(place) * step, radius), with: .color(measure.tone))
                }
            }
            // The names of the months where there is room for them, else the years.
            let isWide: Bool = column >= 32
            var edge: CGFloat = -8
            for (index, month) in history.months.enumerated() where isWide || month.isJanuary || index == 0 {
                let x: CGFloat = column * CGFloat(index)
                // A first year with a few months gives its place to the next one.
                if !isWide, index == 0, let january = history.months.firstIndex(where: \.isJanuary), january > 0,
                   column * CGFloat(january) < 34 { continue }
                guard x >= edge + 6 else { continue }
                let name: String = isWide && !month.isJanuary ? words.month(month.days.lowerBound) : "\(month.year)"
                context.draw(Text(name).font(.system(size: 12)).foregroundStyle(Color.ink3),
                             at: CGPoint(x: isWide ? x + column / 2 : x + 2, y: size.height), anchor: isWide ? .bottom : .bottomLeading)
                edge = x + (isWide ? 0 : 28)
            }
        }
    }

    private static func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }
}
