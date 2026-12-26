import ScreenData
import SwiftUI

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.settle, value: configuration.isPressed)
    }
}

/// The one full button of a page: 50 high, in the accent colour.
struct MainButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Color.accentInk)
                .frame(maxWidth: .infinity, minHeight: 50).background(Color.accent, in: .capsule)
        }
        .buttonStyle(PressStyle()).titleSize()
    }
}

/// Rows in a panel, parted by hairlines that begin at the text.
struct Card<Content: View>: View {
    var inset: CGFloat = 54
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id { Hairline().padding(.leading, inset).padding(.trailing, 16) }
                }
            }
        }
        .panel()
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.hair).frame(height: 1) }
}

extension View {
    func panel(radius: CGFloat = 24) -> some View {
        background(Color.panel, in: .rect(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.edge, lineWidth: 1))
    }
}

/// One line of a card: sign, name, and what it has to say. The value goes below the name when both do not fit.
struct Row<Value: View>: View {
    var symbol: Image
    var title: String
    var isLink = false
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 14) {
            symbol.font(.system(size: 18)).foregroundStyle(Color.ink2).frame(width: 24)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.lineLimit(1)
                    Spacer(minLength: 0)
                    value.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) { name; value }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if isLink { Chevron() }
        }
        .font(.body).foregroundStyle(Color.ink)
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(title).fixedSize(horizontal: false, vertical: true) }
}

extension Row where Value == Text {
    init(_ symbol: String, _ title: String, _ value: String, isLink: Bool = false) {
        self.init(symbol: Image(systemName: symbol), title: title, isLink: isLink) {
            isLink ? Text(value).foregroundStyle(Color.ink2) : Text(value).fontWeight(.semibold)
        }
    }
}

/// A line of a card that is switched on or off.
struct SwitchRow: View {
    var symbol: String?
    var title: String
    var note: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Color.ink2).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.ink)
                    if let note { Text(note).font(.subheadline).foregroundStyle(Color.ink2) }
                }
            }
        }
        .tint(.accent).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
            .accessibilityHidden(true)
    }
}

struct SectionTitle: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.head(20)).foregroundStyle(Color.ink).titleSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 30).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The big title of a place in the tab bar.
struct PageTitle: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.head(33, like: .largeTitle)).tracking(-0.7).foregroundStyle(Color.ink).titleSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The page dissolves before it reaches the tab bar.
struct BarFade: ViewModifier {
    static func stops(_ color: Color) -> [Gradient.Stop] {
        [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.42), .init(color: color, location: 1)]
    }

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            LinearGradient(stops: Self.stops(.ground), startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom).frame(height: 44).allowsHitTesting(false)
        }
    }
}

extension View {
    func fadesUnderBar() -> some View { modifier(BarFade()) }
}

/// A short answer over the page that leaves by itself.
struct Answer: ViewModifier {
    @Binding var text: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text {
                Text(text).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 18).frame(minHeight: 44).glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                    .task(id: text) {
                        AccessibilityNotification.Announcement(text).post()
                        try? await Task.sleep(for: .seconds(2))
                        self.text = nil
                    }
            }
        }
        .animation(.settle, value: text)
    }
}

extension Words {
    /// A moment of the phone's clock, for what the phone did itself.
    func time(_ date: Date) -> String {
        time(Clock.minute(Int(date.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT(for: date)))
    }
}

extension View {
    /// The page's name for the journal, should the screen stand still while it is there.
    func called(_ name: String) -> some View {
        onAppear { Standstill.entered(name) }.onDisappear { Standstill.left(name) }
    }

    /// For the pictures: once this page, asked for under one of `names`, has what it shows, it counts as settled after
    /// its animation (`Show.settled`). The first name also says where somebody was, should the screen stand still.
    func settles(_ names: String..., when isReady: Bool = true, after animation: Duration = .seconds(1)) -> some View {
        called(names.first ?? "?").task(id: isReady) {
            if isReady, let page: String = Show.asked.page, names.contains(page) { Show.settled(after: animation) }
        }
    }
}
