import AppCore
import AppSources
import SwiftUI
import UIKit
import WatchLink

// The views of this folder are cut small and their types written out: in one piece Apple's compiler gives up on them.

/// What the one button of an app or a map shows.
enum GetPhase: Equatable {
    case ask(String)
    case moving(Double)
    case waiting
    /// Something happens by itself at this time at the latest, after a wait of so many seconds.
    case until(Date, of: TimeInterval)
    case done(String)
    /// What is wrong, in two or three words. A touch tries again.
    case failed(String)

    init(_ button: AppButton) {
        switch button {
        case .get: self = .ask("Get")
        case .update: self = .ask("Update")
        case .moving(let share): self = .moving(share)
        case .waiting: self = .waiting
        case .installed: self = .done("Installed")
        case .failed(let failure): self = .failed(failure.words)
        }
    }

    /// Which of the faces shows: a change of this cross-fades, a change of the share only moves the bar.
    var face: Int {
        switch self {
        case .ask: 0
        case .moving, .waiting, .until: 1
        case .done: 2
        case .failed: 3
        }
    }
}

/// The button that is its own progress: 50 high, or small in a row.
struct GetButton: View {
    var phase: GetPhase
    var isSmall = false
    /// What waiting is called, where "Waiting for watch" does not say it.
    var waiting: String?
    var get: () -> Void
    /// Nil leaves out the cross.
    var stop: (() -> Void)?

    var body: some View {
        content
            .frame(width: isSmall ? 104 : nil, height: isSmall ? 44 : 50)
            .frame(maxWidth: isSmall ? nil : .infinity)
            .animation(.easeInOut(duration: 0.18), value: phase.face)
            .fixedPlaceSize()
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .ask(let title): ask(title)
        case .moving(let share): progress(share)
        case .waiting: progress(nil)
        case .until(let end, let length):
            TimelineView(.periodic(from: .now, by: 1)) { time in countdown(end.timeIntervalSince(time.date), length) }
        case .done(let word): done(word)
        case .failed(let words): failed(words)
        }
    }

    private func ask(_ title: String) -> some View {
        Button(action: get) {
            Text(title).font(.system(isSmall ? .subheadline : .body, weight: .semibold))
                .foregroundStyle(Color.accentInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.accent, in: .capsule)
        }
        .buttonStyle(PressStyle()).transition(.opacity)
    }

    private func done(_ word: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
            Text(word).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.system(isSmall ? .subheadline : .body, weight: .semibold)).foregroundStyle(Color.energy)
        .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
    }

    private func failed(_ words: String) -> some View {
        Button(action: get) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                Text(words).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
            }
            .font(.system(isSmall ? .footnote : .body, weight: .semibold)).foregroundStyle(Color.bad)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.raised, in: .capsule)
        }
        .buttonStyle(PressStyle()).transition(.opacity)
        .accessibilityLabel(words).accessibilityHint("Try again")
    }

    private func countdown(_ left: TimeInterval, _ length: TimeInterval) -> some View {
        let seconds: Int = max(1, Int(left.rounded(.up)))
        let clock: String = Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
        return progress(1 - max(0, min(1, left / length)), left > 0 ? "Up to \(clock)" : "Any moment")
    }

    /// The bar, or without a share the wait for the watch.
    private func progress(_ share: Double?, _ text: String? = nil) -> some View {
        ZStack {
            Capsule().fill(Color.raised)
            if let share { bar(share) }
            HStack(spacing: 0) {
                words(share, text).frame(maxWidth: .infinity)
                if let stop { cross(stop) }
            }
        }
        .clipShape(.capsule).transition(.opacity)
    }

    private func bar(_ share: Double) -> some View {
        Rectangle().fill(Color.energyFill)
            .scaleEffect(x: max(0, min(1, share)), anchor: .leading)
            .animation(.linear(duration: 0.3), value: share)
    }

    private func words(_ share: Double?, _ given: String?) -> some View {
        let text: String = given ?? share.map { "\(Int(($0 * 100).rounded()))%" } ?? waiting ?? (isSmall ? "Waiting" : "Waiting for watch")
        return Text(text).font(.system(isSmall ? .footnote : .subheadline, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func cross(_ stop: @escaping () -> Void) -> some View {
        Button(action: stop) {
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink2)
                .frame(width: isSmall ? 36 : 44, height: isSmall ? 44 : 50).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityLabel("Stop")
    }
}

/// The button of one app, wherever it stands.
struct AppGetButton: View {
    var book: Book
    var app: ListedApp
    var isSmall = false

    var body: some View {
        if let button: AppButton = app.button {
            GetButton(phase: GetPhase(button), isSmall: isSmall,
                      get: { book.apps.get(app, isWatchThere: book.watch.isConnected) },
                      stop: { book.apps.stop(app.id) })
        }
    }
}

/// An app as it looks on the watch: its source's picture, else the maker's store's, else a calm tile with its initials.
struct AppPicture: View {
    var app: ListedApp
    var size: CGFloat
    var pictures: StorePictures?

    var body: some View {
        picture
            .frame(width: size, height: size).clipShape(.circle)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var picture: some View {
        if let icon: URL = app.offer?.icon {
            RemotePicture(url: icon) { tile }
        } else if let pictures, app.onWatch?.isBuiltIn != true {
            StorePicture(id: app.id, pictures: pictures) { tile }
        } else {
            tile
        }
    }

    private var tile: some View {
        ZStack {
            Circle().fill(Color.raised)
            Text(initials).font(.figure(size * 0.28, .semibold)).foregroundStyle(Color.ink)
        }
    }

    private var initials: String {
        let words: [Substring] = app.name.split(separator: " ")
        return String(words.prefix(2).compactMap(\.first)).uppercased()
    }
}

/// The store's picture of an app: there at once if the iPhone has it, else it fades in over the placeholder.
private struct StorePicture<Placeholder: View>: View {
    var id: String
    var pictures: StorePictures
    @ViewBuilder var placeholder: Placeholder

    @State private var found: UIImage?

    var body: some View {
        let image: UIImage? = found ?? pictures.ready(id)
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                placeholder.transition(.opacity)
            }
        }
        .task(id: id) { await look() }
    }

    private func look() async {
        guard pictures.ready(id) == nil, let image: UIImage = await pictures.picture(id) else { return }
        withAnimation(.easeIn(duration: 0.25)) { found = image }
    }
}

/// A picture from a source, kept for as long as the app runs.
struct RemotePicture<Placeholder: View>: View {
    var url: URL?
    /// It shows single pixels, which stay sharp.
    var isPixels = false
    @ViewBuilder var placeholder: Placeholder

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().interpolation(isPixels ? .none : .medium).scaledToFill()
            } else {
                placeholder
            }
        }
        .task(id: url) { image = await PictureCache.shared.image(url) }
    }
}

@MainActor
private final class PictureCache {
    static let shared = PictureCache()
    private let kept = NSCache<NSURL, UIImage>()

    func image(_ url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if let image = kept.object(forKey: url as NSURL) { return image }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        kept.setObject(image, forKey: url as NSURL)
        return image
    }
}

extension AppFailure {
    var words: String {
        switch self {
        case .source(.unreachable): "No connection"
        case .source(.damaged): "Damaged file"
        case .source(.tooNew): "Update this app"
        case .source(.notASource), .source(.badLink): "Not a source"
        case .wrongFile: "Wrong file"
        case .watch(.noRoom): "Watch full"
        case .watch(.noPlace): "Too many apps"
        case .watch(.refused): "Not accepted"
        case .watch(.interrupted), .watch(.cancelled): "Cut off"
        case .watch(.missing): "Not installed"
        }
    }
}

extension WatchApp.Kind {
    var title: String {
        switch self {
        case .app, .other: "App"
        case .face: "Watch face"
        case .field: "Data field"
        case .widget: "Widget"
        case .audio: "Audio"
        }
    }
}

/// A size as the iPhone writes it.
func sizeText(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file)) }
