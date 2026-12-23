import Foundation
import ScreenData

/// What the pictures ask for at launch: `-sample normal -page today`. In a release build it is always empty.
struct Show: Sendable {
    var sample: SampleWatch.State?
    /// The design's page name, and after a dot a value for it.
    var page: String?
    var value: Double?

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
        #endif
        return show
    }()
}
