import SwiftUI
import UIKit

/// A finger moving along a chart. It begins only where and in the direction the chart allows, so that the page still
/// scrolls, and it goes before the swipe back.
struct Scrub: UIGestureRecognizerRepresentable {
    /// Place of the first touch and speed at the start.
    var begins: (CGPoint, CGPoint) -> Bool = { abs($1.x) > abs($1.y) }
    var move: (CGPoint) -> Void
    var end: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var begins: (CGPoint, CGPoint) -> Bool = { _, _ in true }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let now = pan.location(in: view), moved = pan.translation(in: view)
            return begins(CGPoint(x: now.x - moved.x, y: now.y - moved.y), pan.velocity(in: view))
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.begins = begins
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.begins = begins
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: move(context.converter.localLocation)
        case .ended, .cancelled, .failed: end()
        default: break
        }
    }
}
