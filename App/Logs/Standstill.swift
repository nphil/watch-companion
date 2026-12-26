import Foundation
import Synchronization

/// Notices when the screen stands still: the main thread answers nothing for some seconds while the app is in front. The
/// page and the moment go into a file at once, because whoever sees it closes the app; the next start writes it into the
/// journal. The way there in the code comes from iOS (`CrashNotes`).
enum Standstill {
    private struct State {
        /// The pages that are there, the newest last.
        var pages: [String] = []
        var asked: ContinuousClock.Instant?
        var isInFront = false
        var isNoted = false
    }

    private static let state = Mutex(State())
    private static let file = URL.applicationSupportDirectory.appending(path: "standstill.txt")
    private static let queue = DispatchQueue(label: "standstill", qos: .utility)
    private static let patience = Duration.seconds(4)
    nonisolated(unsafe) private static var timer: (any DispatchSourceTimer)?

    /// Tells of the last one, and watches from now on.
    @MainActor
    static func follow(_ journal: Journal) {
        if let words = try? String(contentsOf: file, encoding: .utf8) { journal.note("The screen stood still: \(words)", .problem) }
        try? FileManager.default.removeItem(at: file)
        timer = makeTimer()
    }

    /// Made off the main actor: a closure written there may only run there.
    private static func makeTimer() -> any DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(300))
        timer.setEventHandler { look() }
        return timer
    }

    /// Only in front: in the background iOS stops the app whenever it likes.
    static func isInFront(_ isInFront: Bool) {
        let changes = state.withLock { state in
            defer { (state.isInFront, state.asked) = (isInFront, nil) }
            return state.isInFront != isInFront
        }
        // Never suspended twice, never let go while suspended.
        if changes { isInFront ? timer?.resume() : timer?.suspend() }
    }

    static func entered(_ page: String) { state.withLock { $0.pages.append(page) } }
    static func left(_ page: String) {
        state.withLock { state in
            if let i = state.pages.lastIndex(of: page) { state.pages.remove(at: i) }
        }
    }

    private static func look() {
        let now = ContinuousClock.now
        let (asks, words): (Bool, String?) = state.withLock { state in
            guard state.isInFront else { return (false, nil) }
            guard let asked = state.asked else {
                state.asked = now
                return (true, nil)
            }
            guard asked.duration(to: now) > patience, !state.isNoted else { return (false, nil) }
            state.isNoted = true
            let seconds: Double = asked.duration(to: now) / .seconds(1)
            let since: String = Date.now.addingTimeInterval(-seconds).formatted(.iso8601)
            let look = Look.shared.choice
            return (false, "since \(since), pages: \(state.pages.suffix(6).joined(separator: " > ")), "
                + "look: \(look.clock) \(look.light) \(look.dark)")
        }
        if let words { try? words.write(to: file, atomically: true, encoding: .utf8) }
        if asks { DispatchQueue.main.async { answered() } }
    }

    @MainActor
    private static func answered() {
        let wasNoted = state.withLock { state in
            defer { (state.asked, state.isNoted) = (nil, false) }
            return state.isNoted
        }
        guard wasNoted, let words = try? String(contentsOf: file, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: file)
        LinkModel.shared.journal.note("The screen stood still for a while: \(words)", .problem)
    }
}
