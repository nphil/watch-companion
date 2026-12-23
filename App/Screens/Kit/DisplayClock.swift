import SwiftUI

/// The iPhone's own frames, up to 120 a second.
@MainActor
final class DisplayClock: FrameClock {
    private var link: CADisplayLink?

    var now: Double { CACurrentMediaTime() }

    func start(_ frame: @escaping @MainActor (Double) -> Void) {
        stop()
        let link = CADisplayLink(target: Target(frame), selector: #selector(Target.fire))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    /// A display link holds its target; this one holds nothing.
    private final class Target: NSObject {
        let frame: @MainActor (Double) -> Void
        init(_ frame: @escaping @MainActor (Double) -> Void) { self.frame = frame }
        @MainActor @objc func fire(_ link: CADisplayLink) { frame(link.targetTimestamp) }
    }
}
