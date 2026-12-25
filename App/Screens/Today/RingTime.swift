import Observation
import ScreenData

/// Calls before every picture the screen draws, from `start` to `stop`, with the moment that picture appears.
@MainActor
protocol FrameClock: AnyObject {
    var now: Double { get }
    func start(_ frame: @escaping @MainActor (Double) -> Void)
    func stop()
}

/// The moment under the mark, and how it moves. Only `shown` changes with every frame; everything else changes when
/// there is something new to draw.
@MainActor
@Observable
final class RingTime {
    private(set) var shown = 0.0
    /// The moment to tell about: five minutes apart, or exactly the newest reading.
    private(set) var told = 0.0
    /// `shown` when a piece of the ring last had to show another day: all that pieces need, without following every frame.
    private(set) var turned = 0.0
    @ObservationIgnored private var step = 0
    private(set) var range = 0.0...0.0
    private(set) var isResting = true

    /// On the newest reading. It stays there when newer ones come.
    var isLive: Bool { told >= range.upperBound }

    @ObservationIgnored private var glide: Glide?
    @ObservationIgnored private var began = 0.0
    @ObservationIgnored private var pulled = 0.0
    @ObservationIgnored private var clicks = Clicks.ring
    /// A hand turns it, so it clicks. Moving on by itself with new readings it is quiet.
    @ObservationIgnored private var isByHand = false
    @ObservationIgnored var isStill = false
    private let clock: any FrameClock

    init(clock: any FrameClock) { self.clock = clock }

    /// The first readings, or newer ones: from the newest, or on its way there, it moves on to the new newest. Elsewhere it
    /// stays, and under a finger, which finds its end by itself.
    func set(_ new: ClosedRange<Double>, jumps: Bool) {
        guard new != range else { return }
        let follows = glide.map { $0.target >= range.upperBound } ?? (isResting && isLive)
        range = new
        if isResting { isByHand = false }
        if jumps || follows && new.upperBound - shown > 7 * 1440 {
            stop()
            place(new.upperBound)
            isResting = true
        } else if follows {
            move(to: new.upperBound)
        } else if isResting, shown > new.upperBound || shown < new.lowerBound {
            place(min(max(shown, new.lowerBound), new.upperBound))
        }
    }

    // MARK: The finger

    func hold() {
        stop()
        pulled = shown
        isResting = false
        takeInHand()
    }

    private func takeInHand() {
        clicks = .ring
        isByHand = true
        Clicker.shared.wake()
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
        takeInHand()
        move(to: target)
    }

    private func move(to target: Double) {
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
        began = clock.now
        clock.start { [weak self] in self?.frame(at: $0) }
    }

    private func stop() {
        clock.stop()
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
        if isByHand, shown != 0, let click = clicks.move(from: shown, to: minute, within: range, at: clock.now) {
            Clicker.shared.play(click)
        }
        shown = minute
        let now = minute >= range.upperBound - 0.5 ? range.upperBound
            : max((minute / RingTime.telling).rounded(.down) * RingTime.telling, range.lowerBound)
        if now != told { told = now }
        let new = RingLayout.step(shown: minute)
        if new != step { (step, turned) = (new, minute) }
    }

    private static let telling = 5.0
}
