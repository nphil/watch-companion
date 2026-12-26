import Observation
import ScreenData
import SwiftUI

/// The finger's place along the way of one activity, shared by its page and its full map. It stays where the finger
/// left it.
@MainActor @Observable
final class WayFinger {
    /// 0 to 1.
    private(set) var share = 0.5
    private(set) var isHeld = false
    @ObservationIgnored private var clicks = Clicks.night
    @ObservationIgnored private var letGo: Task<Void, Never>?

    init(share: Double? = nil) {
        if let share { (self.share, isHeld) = (share, true) }
    }

    /// The finger is at a place along the way of `metres`, or has left. A click for every bit of it, a harder one at
    /// every whole mile or kilometre.
    func hold(_ place: Double?, metres: Double, words: Words) {
        letGo?.cancel()
        guard let place else { return isHeld = false }
        defer { (share, isHeld) = (place, true) }
        guard isHeld else {
            clicks = .night
            return Clicker.shared.wake()
        }
        // As far apart under the finger as those of a night of eight hours.
        let step: Click? = clicks.move(from: share * 480, to: place * 480, within: 0...480,
                                       at: ProcessInfo.processInfo.systemUptime)
        let each = metres / (words.isImperial ? 1609.344 : 1000)
        if step == .end {
            Clicker.shared.play(.end)
        } else if each > 0, Int(share * each) != Int(place * each) {
            Clicker.shared.play(.mark)
        } else if let step {
            Clicker.shared.play(step)
        }
    }

    /// A touch: the place shows for a moment.
    func tap(_ place: Double) {
        letGo?.cancel()
        (share, isHeld) = (place, true)
        letGo = Task {
            guard (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            isHeld = false
        }
    }

    func step(_ up: Bool) { tap(min(max(share + (up ? 0.02 : -0.02), 0), 1)) }
}
