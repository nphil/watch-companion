import Foundation
import ScreenData

/// What the pictures ask for at launch: `-sample normal -page today`, and `-map real` to look for trails on the real map
/// instead of the made-up one. In a release build it is always empty.
struct Show: Sendable {
    var sample: SampleWatch.State?
    /// The design's page name, and after a dot a value for it.
    var page: String?
    var value: Double?
    var hasRealMap = false

    static let asked: Show = {
        var show = Show()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        func after(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        show.sample = after("-sample").flatMap(SampleWatch.State.init)
        if let words = after("-page")?.split(separator: ".") {
            show.page = String(words[0])
            show.value = words.count > 1 ? Double(words[1]) : nil
        }
        show.hasRealMap = after("-map") == "real"
        #endif
        return show
    }()

    /// Things still being made that a picture would miss, like the map under a route.
    @MainActor static var unfinished = 0
    @MainActor private static var hasSettled = false

    /// For the pictures: the asked page is open and shows what it has. Once its animation is over, and nothing is
    /// unfinished, the app writes the file `settled` into its temporary folder: the cue for `tools/pictures.py`.
    /// Only the first call counts, and only after `-sample`.
    @MainActor
    static func settled(after animation: Duration = .seconds(1)) {
        #if DEBUG
        guard asked.sample != nil, !hasSettled else { return }
        hasSettled = true
        // A task of its own: the page's would end with it, and cut the wait short.
        Task {
            try? await Task.sleep(for: animation)
            if unfinished > 0 {
                while unfinished > 0 { try? await Task.sleep(for: .milliseconds(50)) }
                try? await Task.sleep(for: .milliseconds(400))  // it fades in
            }
            try? Data().write(to: URL.temporaryDirectory.appending(path: "settled"))
        }
        #endif
    }
}
