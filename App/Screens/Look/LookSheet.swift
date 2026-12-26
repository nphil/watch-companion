import ScreenData
import SwiftUI
import WidgetKit

/// Clock and colours, over Today, which shows every choice at once. Any clock goes with any theme.
struct LookSheet: View {
    /// The pictures ask for one of them: `-page look.1`.
    @State private var shelf = Show.asked.page == "look" ? Shelf.allCases[Int(Show.asked.value ?? 0)] : .clocks
    @Environment(\.colorScheme) private var scheme

    enum Shelf: String, CaseIterable, Identifiable {
        case clocks, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var body: some View {
        let choice = Look.shared.choice, theme = Look.shared.theme(scheme)
        VStack(spacing: 14) {
            Picker("Look", selection: Binding { shelf } set: { turn(to: $0) }) {
                ForEach(Shelf.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).padding(.horizontal, 16)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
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
                .task(id: shelf) { reader.scrollTo(chosen(choice), anchor: .center) }  // once the row is laid out
            }
            .frame(height: 142)
        }
        .padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
        .task { if shelf != .clocks { turn(to: shelf) } }
        .sensoryFeedback(.selection, trigger: choice)
        .settles("look", after: .seconds(2))
    }

    /// Light or dark, the app shows what is being chosen, whatever the iPhone is set to. Only a touch may do that, never the
    /// sheet's coming and going: the change draws the whole app anew, and what follows from being drawn could begin it again.
    private func turn(to shelf: Shelf) {
        self.shelf = shelf
        if shelf != .clocks { Self.fade(to: shelf == .dark ? .dark : .light) }
    }

    /// The sheet was closed: as the iPhone is set again.
    static func end() { fade(to: .unspecified) }

    /// The whole app goes softly from one look to the other: a canvas cannot do that by itself.
    private static func fade(to style: UIUserInterfaceStyle? = nil, _ change: () -> Void = {}) {
        for scene in UIApplication.shared.connectedScenes {
            guard let window = (scene as? UIWindowScene)?.keyWindow, style == nil || window.overrideUserInterfaceStyle != style
            else { continue }
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.3
            window.layer.add(fade, forKey: "look")
            if let style { window.overrideUserInterfaceStyle = style }
        }
        change()
    }

    private func chosen(_ choice: Look.Choice) -> String {
        switch shelf {
        case .clocks: choice.clock
        case .light: choice.light
        case .dark: choice.dark
        }
    }

    private func tile(_ id: String, _ name: String, _ isChosen: Bool, _ face: ClockFace, _ theme: Theme,
                      _ change: @escaping (inout Look.Choice) -> Void) -> some View {
        Button {
            var choice = Look.shared.choice
            change(&choice)
            if shelf == .clocks { Look.shared.use(choice) } else { Self.fade { Look.shared.use(choice) } }
            WidgetCenter.shared.reloadAllTimelines()
        } label: {
            VStack(spacing: 7) {
                ClockPicture(face: face, theme: theme).equatable()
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

/// A clock in a theme, small and still, at nine past ten, as in every shop window. One drawing of a fixed size: twenty of
/// them stand in a row and are drawn again with every choice.
struct ClockPicture: View, Equatable {
    var face: ClockFace
    var theme: Theme

    private static let minute = 3 * 1440 + 609.0

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) * 0.4
            Ground.draw(theme, context, size)
            // The motif is drawn for a page and made smaller, or its lines would be too thick.
            let scale = radius / 173, middle = CGPoint(x: size.width / 2 / scale, y: size.height / 2 / scale)
            var page = context
            page.scaleBy(x: scale, y: scale)
            let clock = CGRect(x: middle.x - 173, y: middle.y - 173, width: 346, height: 346)
            let whole = CGSize(width: size.width / scale, height: size.height / scale)
            MotifDrawing(theme: theme, size: whole, clock: clock).draw(&page)
            context.translateBy(x: size.width / 2, y: size.height / 2)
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
