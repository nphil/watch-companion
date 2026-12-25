import ScreenData
import SwiftUI

/// All years side by side, a bar for how long was walked, run or ridden each month. A finger along it takes the map back
/// to that month; a tap on a year, or two fingers on it, leaves that year alone on the map.
struct WaysStrip: View {
    var model: WaysModel
    var words: Words
    @State private var width: CGFloat = 0

    private var page: WaysPage { model.page }

    var body: some View {
        VStack(spacing: 2) {
            bars.frame(height: 34)
            labels
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(Scrub(move: { move(to: $0.x) }, end: { model.hold(nil) }))
        .onTapGesture { place in model.narrow(to: month(at: place.x) / 12) }
        .simultaneousGesture(MagnifyGesture().onChanged(pinch))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
        .onAppear { Clicker.shared.wake() }
        .sensoryFeedback(.selection, trigger: model.year)
        .accessibilityElement()
        .accessibilityLabel("Time")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { direction in
            let now = model.held ?? model.shown.upperBound
            move(toMonth: now + (direction == .increment ? 1 : -1))
        }
        .accessibilityAction(named: "Only this year") { model.narrow(to: (model.held ?? model.shown.upperBound) / 12) }
        .accessibilityAction(named: "All years") {
            model.hold(nil)
            if model.year != nil { model.narrow(to: nil) }
        }
    }

    private var bars: some View {
        let months: [Double] = page.months, shown: ClosedRange<Int> = model.shown
        let held: Int? = model.held, year: Int? = model.year
        return Canvas { context, size in
            let column = size.width / CGFloat(max(months.count, 1))
            let peak: Double = max(months.max() ?? 0, 1)
            if let year {
                let part = CGRect(x: CGFloat(year * 12) * column, y: 0, width: column * 12, height: size.height)
                context.fill(Path(roundedRect: part, cornerRadius: 6), with: .color(.ink.opacity(0.08)))
            }
            for (i, minutes) in months.enumerated() {
                // Years stand apart.
                if i % 12 == 0, i > 0 {
                    let line = CGRect(x: CGFloat(i) * column, y: size.height - 6, width: 0.5, height: 6)
                    context.fill(Path(line), with: .color(.faint))
                }
                guard minutes > 0 else { continue }
                let height = max(CGFloat(minutes / peak) * size.height, 2), thickness = max(column * 0.7, 1)
                let bar = CGRect(x: CGFloat(i) * column + (column - thickness) / 2, y: size.height - height,
                                 width: thickness, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: min(thickness / 2, 2)),
                             with: .color(shown.contains(i) ? .accent : .ink3.opacity(0.35)))
            }
            if let held {
                let mark = CGRect(x: (CGFloat(held) + 0.5) * column - 1, y: -2, width: 2, height: size.height + 2)
                context.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(.ink))
            }
        }
    }

    /// "2021", "’21" where the years are narrow, every other one where they are narrower still.
    private var labels: some View {
        let each: CGFloat = width / CGFloat(max(page.years, 1))
        let step: Int = each > 0 && each < 24 ? 2 : 1
        return HStack(spacing: 0) {
            ForEach(0..<page.years, id: \.self) { year in
                let number: Int = page.firstYear + year
                let text: String = each >= 38 ? "\(number)" : "’\(number % 100 < 10 ? "0" : "")\(number % 100)"
                Text((page.years - 1 - year) % step == 0 ? text : "")
                    .fontWeight(model.year == year ? .semibold : .regular)
                    .foregroundStyle(model.year == year ? Color.ink : .ink2)
                    .lineLimit(1).fixedSize().frame(maxWidth: .infinity)
            }
        }
        .font(.system(size: 12)).monospacedDigit().frame(height: 16)
    }

    private var spoken: String {
        if let held = model.held { return words.month(held, of: page.firstYear) }
        return model.year.map { "\(page.firstYear + $0)" } ?? "All years"
    }

    private func month(at x: CGFloat) -> Int {
        let count = page.months.count
        guard width > 0 else { return 0 }
        return min(max(Int(x / width * CGFloat(count)), 0), count - 1)
    }

    private func move(to x: CGFloat) { move(toMonth: month(at: x)) }

    /// A click for each month, a harder one into another year.
    private func move(toMonth month: Int) {
        let before = model.held
        model.hold(month)
        guard let now = model.held, now != before else { return }
        Clicker.shared.play(before.map { $0 / 12 != now / 12 } == true ? .mark : .step)
    }

    /// Two fingers apart: the year between them. Together: all of them.
    private func pinch(_ pinch: MagnifyGesture.Value) {
        if pinch.magnification > 1.25, model.year == nil {
            model.narrow(to: month(at: pinch.startLocation.x) / 12)
        } else if pinch.magnification < 0.8, model.year != nil {
            model.narrow(to: nil)
        }
    }
}
