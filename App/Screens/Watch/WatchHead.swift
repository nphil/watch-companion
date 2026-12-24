import Faces
import ScreenData
import SwiftUI

/// The watch with the face it shows, and beside it its battery. Each opens its own page.
struct WatchHead: View {
    var book: Book
    var battery: BatteryPage?
    var openFaces: () -> Void
    var openBattery: () -> Void
    var drawn: () -> Void

    @Environment(\.displayScale) private var scale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                face
                charge.frame(maxWidth: .infinity)
            }
            VStack(spacing: 20) { face; charge }.frame(maxWidth: .infinity)
        }
        .buttonStyle(PressStyle())
    }

    /// The face on the watch. While that is not known, the one that would go there, and no name that says otherwise.
    @ViewBuilder
    private var face: some View {
        let shown: FaceDesign? = book.faces.shown(book.faceApp)
        let picture: FaceDesign? = shown ?? book.faces.design(book.faces.status.chosen) ?? book.faces.designs.first
        if let picture {
            Button(action: openFaces) {
                VStack(spacing: 8) {
                    LiveFace(book: book, design: picture, glass: Glass.size(caseWidth: 160, scale)) { _ in drawn() }
                    HStack(spacing: 6) {
                        Text(shown?.name ?? "Faces").font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                        Chevron()
                    }
                }
                .contentShape(.rect)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(shown.map { "Face, \($0.name)" } ?? "Faces")
        }
    }

    @ViewBuilder
    private var charge: some View {
        if battery != nil {
            Button(action: openBattery) { chargeWords.contentShape(.rect) }
        } else {
            chargeWords
        }
    }

    private var chargeWords: some View {
        VStack(spacing: 8) {
            BatteryRing(percent: book.watch.battery)
            if let battery {
                HStack(spacing: 6) {
                    Text(battery.left).font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                    Chevron()
                }
            }
            if let fact = book.watch.fact { Text(fact).font(.subheadline).foregroundStyle(Color.ink2) }
        }
        .multilineTextAlignment(.center)
    }
}

/// The percentage in its ring, and beside it how long that lasts once the app knows.
struct BatteryHead: View {
    var watch: Book.Watch
    var battery: BatteryPage?
    var open: () -> Void

    var body: some View {
        let fact = watch.fact
        if let battery {
            Button(action: open) {
                HStack(spacing: 24) {
                    BatteryRing(percent: watch.battery)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(battery.left)
                            .font(.head(29, like: .title)).foregroundStyle(Color.ink).titleSize()
                        if let fact { Text(fact).foregroundStyle(Color.ink2) }
                    }
                    Spacer(minLength: 0)
                    Chevron().padding(.trailing, 16)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
        } else {
            VStack(spacing: 12) {
                BatteryRing(percent: watch.battery)
                if let fact { Text(fact).foregroundStyle(Color.ink2) }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct BatteryRing: View {
    var percent: Int?

    var body: some View {
        if let percent {
            ZStack {
                Circle().stroke(Color.raised, lineWidth: 12)
                Circle().trim(from: 0, to: Double(percent) / 100)
                    .stroke(Color.energy, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(percent)%").font(.figure(24, .semibold)).foregroundStyle(Color.ink)
            }
            .frame(width: 84, height: 84).padding(10)
            .accessibilityElement(children: .ignore).accessibilityLabel("Battery").accessibilityValue("\(percent)%")
        }
    }
}

private extension BatteryPage {
    var left: String { daysLeft == 1 ? "1 day left" : "\(daysLeft) days left" }
}

private extension Book.Watch {
    /// What the connection does, where it is not simply there.
    var fact: String? {
        isSyncing ? "Syncing" : isConnecting ? "Connecting" : isConnected ? nil : "Not connected"
    }
}
