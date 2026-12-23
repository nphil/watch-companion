/// What a finger feels while it moves along something.
public enum Click: Sendable {
    /// One step: short and dry.
    case step
    /// A step that counts more, like a full hour or the next stage of a night.
    case mark
    /// The end: like a stop.
    case end
}

/// When it clicks while a hand moves through time: at every step, harder at every mark, and once at an end, like a good
/// dial. Moved faster it leaves steps out, because more clicks than a finger can tell apart are only a buzz.
/// Places in minutes, times in seconds.
public struct Clicks: Sendable {
    private static let mostInASecond = 24.0
    /// A resting finger trembles by as much. An end is reached this close to it: things glide into it ever slower.
    private static let play = 2.0

    /// The distances it clicks at, the finest first.
    private let steps: [Double]
    private let marks: Double
    private var speed = 0.0
    private var moved = 0.0
    private var since: Double?
    /// Where it clicked last, until that place was left.
    private var place: Double?

    /// The ring of the day: its bars, then half hours, hours and a few hours.
    public static let ring = Clicks(steps: [10, 30, 60, 180], marks: 60)
    /// A night: every five minutes. Its stages are the marks.
    public static let night = Clicks(steps: [5, 15, 30, 60], marks: .infinity)

    init(steps: [Double], marks: Double) {
        (self.steps, self.marks) = (steps, marks)
    }

    /// It went from one moment to another and is there at `time`.
    public mutating func move(from: Double, to: Double, within range: ClosedRange<Double>, at time: Double) -> Click? {
        measure(abs(to - from), at: time)
        if let place, abs(from - place) > Self.play { self.place = nil }
        guard let (next, click) = Self.end(from, to, range) ?? step(from, to, range), next != place else { return nil }
        place = next
        return click
    }

    private static func end(_ from: Double, _ to: Double, _ range: ClosedRange<Double>) -> (Double, Click)? {
        let first = range.lowerBound + play, last = range.upperBound - play
        if from < last && to >= last { return (range.upperBound, .end) }
        if from > first && to <= first { return (range.lowerBound, .end) }
        return nil
    }

    /// The last step it passed, at the distance that suits its speed.
    private func step(_ from: Double, _ to: Double, _ range: ClosedRange<Double>) -> (Double, Click)? {
        let size = steps.first { speed <= $0 * Self.mostInASecond } ?? steps[steps.count - 1]
        let place = (to / size).rounded(to > from ? .down : .up) * size
        guard to > from ? place > from : place < from, range.contains(place) else { return nil }
        return (place, place.truncatingRemainder(dividingBy: marks) == 0 && marks.isFinite ? .mark : .step)
    }

    /// The speed over the last moments. Touches can come several at a time.
    private mutating func measure(_ minutes: Double, at time: Double) {
        moved += minutes
        guard let since else { return self.since = time }
        let passed = time - since
        guard passed >= 0.006 else { return }
        speed += (moved / passed - speed) * min(passed / 0.04, 1)
        (moved, self.since) = (0, time)
    }
}
