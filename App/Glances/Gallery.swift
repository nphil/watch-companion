#if DEBUG
import Glance
import ScreenData
import SwiftUI
import WidgetKit

/// Every widget in its size and in each way iOS draws it, for the pictures. The simulator cannot put widgets on its
/// Home Screen by a command. iOS's own tinting is only imitated here.
struct Gallery: View {
    var book: Book
    @State private var glance: Glance?

    static let pages = ["widgets", "widgetstinted", "widgetslock", "transfer"]
    static var isAsked: Bool { Show.asked.page.map(pages.contains) ?? false }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(0xB9A7C9, 0x4A3A63), Color(0xE9C9B8, 0x1B2440)], startPoint: .topLeading,
                           endPoint: .bottomTrailing).ignoresSafeArea()
            if let glance { page(glance) }
        }
        .settles("widgets", "widgetstinted", "widgetslock", "transfer", when: glance != nil)
        .task(id: book.isSample) {
            guard book.isSample else { return }
            let now: Double = book.now
            glance = await book.read { try Glance($0, battery: .init(49, at: now)) } ?? nil
        }
    }

    @ViewBuilder
    private func page(_ glance: Glance) -> some View {
        switch Show.asked.page {
        case "widgets": HomeWidgets(glance: glance, now: book.now, words: book.words, isTinted: false)
        case "widgetstinted": HomeWidgets(glance: glance, now: book.now, words: book.words, isTinted: true)
        case "widgetslock": LockWidgets(glance: glance, now: book.now, words: book.words)
        default: TransferLooks(words: book.words)
        }
    }
}

private struct HomeWidgets: View {
    var glance: Glance
    var now: Double
    var words: Words
    var isTinted: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 22) {
                Tile(isTinted: isTinted) { TodayGlance(glance: glance, now: now, words: words, isWide: false) }
                Tile(isTinted: isTinted) { SleepGlance(glance: glance, now: now, words: words, isWide: false) }
            }
            Tile(isWide: true, isTinted: isTinted) { TodayGlance(glance: glance, now: now, words: words, isWide: true) }
            Tile(isWide: true, isTinted: isTinted) { SleepGlance(glance: glance, now: now, words: words, isWide: true) }
            HStack(spacing: 22) {
                if let battery = glance.battery {
                    Tile(isTinted: isTinted) { WatchGlance(battery: battery, isOld: false, now: now, words: words) }
                }
                // Three hours without the watch.
                Tile(isTinted: isTinted) { TodayGlance(glance: glance, now: now + 180, words: words, isWide: false) }
            }
        }
    }
}

private struct Tile<Content: View>: View {
    var isWide = false
    var isTinted: Bool
    @ViewBuilder var content: Content

    var body: some View {
        let shape: RoundedRectangle = .rect(cornerRadius: 26, style: .continuous)
        if isTinted {
            content.environment(\.widgetRenderingMode, .accented).environment(\.colorScheme, .dark)
                .frame(width: isWide ? 338 : 158, height: 158)
                .grayscale(1).colorMultiply(Color(0xF6C177, 0xF6C177))
                .background(Color.black.opacity(0.55), in: shape)
        } else {
            content.frame(width: isWide ? 338 : 158, height: 158).background(Color.ground, in: shape).clipShape(shape)
        }
    }
}

private struct LockWidgets: View {
    var glance: Glance
    var now: Double
    var words: Words

    var body: some View {
        VStack(spacing: 30) {
            VStack(spacing: 14) {
                LineGlance(glance: glance, now: now, words: words).font(.system(size: 17, weight: .medium))
                HStack(spacing: 14) {
                    night
                    energy(nil)
                    battery
                }
                HStack(spacing: 14) {
                    heart(nil)
                    // Three hours without the watch.
                    heart(glance.heart.map { words.shortStamp($0.minute, now: now) })
                    energy(glance.energy.map { words.shortStamp($0.minute, now: now) })
                }
            }
            .environment(\.widgetRenderingMode, .vibrant).environment(\.colorScheme, .dark)
            .foregroundStyle(.white).grayscale(1)
            standBy
            Tile(isTinted: false) { EmptyGlance() }
        }
    }

    @ViewBuilder
    private var night: some View {
        if case .slept(let night) = glance.night {
            NightRowGlance(night: night, words: words).frame(width: 160, height: 72)
        }
    }

    @ViewBuilder
    private var battery: some View {
        if let battery = glance.battery {
            GaugeGlance(value: battery.percent, name: "Watch battery", isSensitive: false) {
                Image(.watch).resizable().scaledToFit().frame(width: 13, height: 13)
            }
            .frame(width: 72, height: 72)
        }
    }

    @ViewBuilder
    private func energy(_ stamp: String?) -> some View {
        if let reading = glance.energy {
            GaugeGlance(value: reading.value, name: "Energy", stamp: stamp) { Image(systemName: "bolt.fill") }
                .frame(width: 72, height: 72)
        }
    }

    @ViewBuilder
    private func heart(_ stamp: String?) -> some View {
        if let reading = glance.heart { HeartGlance(reading: reading, stamp: stamp).frame(width: 72, height: 72) }
    }

    /// At night on the charger: only red light.
    private var standBy: some View {
        HStack(spacing: 22) {
            TodayGlance(glance: glance, now: now, words: words, isWide: false).frame(width: 158, height: 158)
            SleepGlance(glance: glance, now: now, words: words, isWide: false).frame(width: 158, height: 158)
        }
        .environment(\.widgetRenderingMode, .vibrant).environment(\.colorScheme, .dark)
        .grayscale(1).colorMultiply(Color(0xFF3B30, 0xFF3B30))
        .frame(maxWidth: .infinity).padding(.vertical, 14).background(Color.black)
    }
}

private struct TransferLooks: View {
    var words: Words

    private static let looks: [(Transfer, TransferState)] = [
        (Transfer(.map, id: "a", name: "Trail map"), TransferState(.moving, share: 0.42, minutesLeft: 12)),
        (Transfer(.app, id: "b", name: "Compass Pro"), TransferState(.waiting, share: 0.64)),
        (Transfer(.route, id: "c", name: "Morning loop"), TransferState(.done, share: 1)),
        (Transfer(.map, id: "d", name: "City map"), TransferState(.failed, share: 0.2)),
    ]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(Self.looks, id: \.0) { transfer, state in
                island(transfer, state)
                TransferBanner(transfer: transfer, state: state, isStale: false, words: words)
                    .background(Color.ground, in: .rect(cornerRadius: 26, style: .continuous))
            }
        }
        .padding(.horizontal, 14)
    }

    private func island(_ transfer: Transfer, _ state: TransferState) -> some View {
        HStack {
            TransferSign(kind: transfer.kind).frame(width: 18, height: 18).foregroundStyle(Color.accent)
            Spacer()
            TransferRing(state: state)
        }
        .padding(.horizontal, 10).frame(width: 214, height: 37).background(.black, in: .capsule)
        .environment(\.colorScheme, .dark)
    }
}
#endif
