import ScreenData
import SwiftUI
import WidgetKit

/// Clock and colours, over Today, which shows every choice at once. Any clock goes with any theme.
struct LookSheet: View {
    /// What the page behind shows meanwhile: a light theme also on an iPhone that is dark now.
    @Binding var scheme: ColorScheme?
    @State private var shelf = Shelf.clocks
    @Environment(\.colorScheme) private var current

    enum Shelf: String, CaseIterable, Identifiable {
        case clocks, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var body: some View {
        let choice = Look.shared.choice, theme = Look.shared.theme(scheme ?? current)
        VStack(spacing: 14) {
            Picker("Look", selection: $shelf) {
                ForEach(Shelf.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).padding(.horizontal, 16)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        if shelf == .clocks {
                            ForEach(ClockFace.allCases) { face in
                                tile(face.id, face.name, choice.clock == face.id, face, theme) { $0.clock = face.id }
                            }
                        } else {
                            ForEach(Theme.all.filter { $0.isDark == (shelf == .dark) }) { one in
                                tile(one.id, one.name, one == theme, ClockFace(rawValue: choice.clock) ?? .atelier, one) {
                                    if one.isDark { $0.dark = one.id } else { $0.light = one.id }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .id(shelf)
                .onAppear { reader.scrollTo(chosen(choice, theme), anchor: .center) }
            }
            .frame(height: 142)
        }
        .padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: shelf) {
            withAnimation(.easeInOut(duration: 0.3)) { if shelf != .clocks { scheme = shelf == .dark ? .dark : .light } }
        }
        .sensoryFeedback(.selection, trigger: choice)
    }

    private func chosen(_ choice: Look.Choice, _ theme: Theme) -> String { shelf == .clocks ? choice.clock : theme.id }

    private func tile(_ id: String, _ name: String, _ isChosen: Bool, _ face: ClockFace, _ theme: Theme,
                      _ change: @escaping (inout Look.Choice) -> Void) -> some View {
        Button {
            var choice = Look.shared.choice
            change(&choice)
            withAnimation(.easeInOut(duration: 0.3)) { Look.shared.use(choice) }
            WidgetCenter.shared.reloadAllTimelines()
        } label: {
            VStack(spacing: 7) {
                ClockPicture(face: face, theme: theme)
                    .frame(width: 96, height: 104).clipShape(.rect(cornerRadius: 20))
                    .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.edge) }
                    .padding(3)
                    .overlay { if isChosen { RoundedRectangle(cornerRadius: 23).strokeBorder(Color.accent, lineWidth: 3) } }
                Text(name).font(.system(.caption, weight: .semibold)).foregroundStyle(isChosen ? Color.ink : .ink2).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .fixedPlaceSize()
        .id(id)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A clock in a theme, small and still, at nine past ten, as in every shop window.
struct ClockPicture: View {
    var face: ClockFace
    var theme: Theme

    private static let minute = 3 * 1440 + 609.0

    var body: some View {
        GeometryReader { space in
            let size = space.size, radius = min(size.width, size.height) * 0.4
            ZStack {
                Ground(shown: theme)
                Canvas { context, box in
                    // The motif is drawn for a page and made smaller, or its lines would be too thick.
                    let scale = radius / 173, middle = CGPoint(x: box.width / 2 / scale, y: box.height / 2 / scale)
                    var page = context
                    page.scaleBy(x: scale, y: scale)
                    let clock = CGRect(x: middle.x - 173, y: middle.y - 173, width: 346, height: 346)
                    MotifDrawing(theme: theme, size: CGSize(width: box.width / scale, height: box.height / scale), clock: clock).draw(&page)
                    context.translateBy(x: box.width / 2, y: box.height / 2)
                    ClockHours(ring: Self.day, measure: .heart, face: face, theme: theme, shown: Self.minute, isSmall: true)
                        .draw(&context, radius: radius)
                    context.scaleBy(x: radius / 100, y: radius / 100)
                    face.draw(&context, theme)
                    if let hands = face.hands(theme) {
                        draw(hands.hour, &context, turned: Self.minute / 720)
                        draw(hands.minute, &context, turned: Self.minute / 60)
                        draw(hands.hub, &context, turned: 0)
                    } else {
                        context.draw(Text("10:09").font(.figure(34, .semibold)).foregroundStyle(theme.color(.ink)), at: .zero)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ parts: [ClockFace.Part], _ context: inout GraphicsContext, turned: Double) {
        var turning = context
        turning.rotate(by: .degrees(turned * 360))
        for part in parts {
            if let width = part.width {
                turning.stroke(part.path, with: .color(part.color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            } else {
                turning.fill(part.path, with: .color(part.color), style: FillStyle(eoFill: true))
            }
        }
    }

    /// Some hours of a made-up day.
    private static let day = Ring.example(upTo: minute)
}
