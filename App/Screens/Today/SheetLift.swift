import Observation
import SwiftUI

/// How far the sheet of the day is pulled up: 0 at rest under the ring, 1 open. Kept apart so that a pull moves the
/// sheet without rebuilding the page.
@MainActor
@Observable
final class SheetLift {
    fileprivate(set) var share = 0.0
    private(set) var isOpen = false
    /// Points between the two ends.
    @ObservationIgnored fileprivate var way = 1.0
    @ObservationIgnored private var start: Double?

    func pull(by points: Double) {
        let from = start ?? share
        start = from
        let raw = from - points / way
        // Past an end it follows less and less.
        share = raw > 1 ? 1 + (raw - 1) * 0.25 : raw < 0 ? raw * 0.25 : raw
    }

    func release(velocity: Double) {
        start = nil
        settle(open: share - velocity / way * 0.2 > 0.5)
    }

    func settle(open: Bool) {
        withAnimation(.page) {
            share = open ? 1 : 0
            isOpen = open
        }
    }
}

struct Lifted: ViewModifier {
    var lift: SheetLift
    var open: CGFloat
    var closed: CGFloat

    func body(content: Content) -> some View {
        content.offset(y: closed + (open - closed) * lift.share)
            .onChange(of: closed - open, initial: true) { lift.way = max($1, 1) }
    }
}

/// The ring fades and shrinks behind the open sheet and cannot be reached there.
struct BehindSheet: ViewModifier {
    var lift: SheetLift

    func body(content: Content) -> some View {
        let share = min(max(lift.share, 0), 1)
        content.scaleEffect(1 - 0.08 * share).opacity(1 - share)
            .allowsHitTesting(!lift.isOpen).accessibilityHidden(lift.isOpen)
    }
}
