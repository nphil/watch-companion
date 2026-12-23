import Observation
import QuartzCore
import ScreenData
import SwiftUI

/// The moment under the mark, and how it moves. Only `shown` changes with every frame; everything else changes when
/// there is something new to draw.
@MainActor
@Observable
final class RingTime {
    private(set) var shown = 0.0
    /// The moment to tell about: five minutes apart, or exactly the newest reading.
    private(set) var told = 0.0
    /// Changes when a piece of the ring has to show another day.
    private(set) var step = 0
    /// `shown` when the step last changed: all that pieces need, without following every frame.
    @ObservationIgnored private(set) var stepStart = 0.0
    private(set) var range = 0.0...0.0
    private(set) var isResting = true
    /// Goes up when an hour passes the mark, and on arriving at the newest reading.
    private(set) var ticks = 0

    /// On the newest reading. It stays there when newer ones come.
    var isLive: Bool { told >= range.upperBound }

    @ObservationIgnored private var glide: Glide?
    @ObservationIgnored private var began = 0.0
    @ObservationIgnored private var frames: CADisplayLink?
    @ObservationIgnored private var pulled = 0.0
    @ObservationIgnored var isStill = false

    /// The first readings, or newer ones: from the newest it moves on to the new newest, elsewhere it stays.
    func set(_ new: ClosedRange<Double>, jumps: Bool) {
        let wasLive = isLive
        guard new != range else { return }
        range = new
        if jumps || new.upperBound - shown > 7 * 1440 && wasLive { place(new.upperBound) }
        else if wasLive && isResting { go(to: new.upperBound) }
        else if shown > new.upperBound || shown < new.lowerBound { place(min(max(shown, new.lowerBound), new.upperBound)) }
    }

    // MARK: The finger

    func hold() {
        stop()
        pulled = shown
        isResting = false
    }

    /// Follows the finger one to one; past an end it gives less and less.
    func pull(by minutes: Double) {
        pulled += minutes
        let end = min(max(pulled, range.lowerBound), range.upperBound)
        place(pulled == end ? pulled : end + Glide.rubber(pulled - end))
    }

    func release(velocity: Double) {
        run(.release(from: shown, velocity: velocity, within: range))
    }

    func go(to target: Double) {
        let target = min(max(target, range.lowerBound), range.upperBound)
        run(Glide(from: shown, to: target, response: abs(target - shown) > 700 ? 0.56 : 0.38))
    }

    func rest() { if glide == nil { isResting = true } }

    // MARK: Frames

    private func run(_ new: Glide) {
        stop()
        guard !isStill else {
            place(new.target)
            return isResting = true
        }
        glide = new
        isResting = false
        began = CACurrentMediaTime()
        let frames = CADisplayLink(target: Step { [weak self] in self?.frame(at: $0) }, selector: #selector(Step.fire))
        frames.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        frames.add(to: .main, forMode: .common)
        self.frames = frames
    }

    private func stop() {
        frames?.invalidate()
        frames = nil
        glide = nil
    }

    private func frame(at time: Double) {
        guard let glide else { return }
        let passed = max(time - began, 0)
        if glide.isOver(at: passed) {
            stop()
            place(glide.target)
            isResting = true
        } else {
            place(glide.place(at: passed))
        }
    }

    private func place(_ minute: Double) {
        let before = shown
        shown = minute
        let now = minute >= range.upperBound - 0.5 ? range.upperBound
            : max((minute / RingTime.telling).rounded(.down) * RingTime.telling, range.lowerBound)
        if now != told {
            let arrived = now == range.upperBound && told != 0
            if before != 0, arrived || Int(told / 60) != Int(now / 60) { ticks += 1 }
            told = now
        }
        let new = RingLayout.step(shown: minute)
        if new != step {
            stepStart = minute
            step = new
        }
    }

    private static let telling = 5.0

    /// A display link holds its target; this one holds nothing.
    private final class Step: NSObject {
        let act: @MainActor (Double) -> Void
        init(_ act: @escaping @MainActor (Double) -> Void) { self.act = act }
        @MainActor @objc func fire(_ link: CADisplayLink) { act(link.targetTimestamp) }
    }
}
