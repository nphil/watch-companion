import AppCore
import Faces
import SwiftUI

/// The one button of a face, and below it the one thing only a hand on the watch can do.
struct FaceButton: View {
    var book: Book
    var design: FaceDesign

    var body: some View {
        let step: FacesModel.Step = book.faces.step(of: design.id, app: book.faceApp, now: .now)
        VStack(spacing: 10) {
            GetButton(phase: phase(step), waiting: waiting(step), get: { book.use(face: design.id) }, stop: stop(step))
            if step == .choose, let hint: String = book.faceHint {
                Text(hint).font(.subheadline).foregroundStyle(Color.ink2)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).transition(.opacity)
            }
        }
        .animation(.settle, value: step == .choose)
        .sensoryFeedback(.success, trigger: step == .onWatch) { _, isThere in isThere }
    }

    private func phase(_ step: FacesModel.Step) -> GetPhase {
        switch step {
        case .ask: .ask("Use this face")
        case .moving(let share), .sending(let share): .moving(share)
        case .soon(let end): .until(end, of: FacesModel.rhythm)
        case .waitingForWatch, .away, .raise, .choose: .waiting
        case .onWatch: .done("On watch")
        case .refused: .failed("Not accepted")
        case .tooSlow: .failed("Too slow for this watch")
        case .failed(let failure): .failed(failure.words)
        }
    }

    private func waiting(_ step: FacesModel.Step) -> String? {
        switch step {
        case .away: "Sends when connected"
        case .raise: "Raise your wrist"
        case .choose: "Choose it on watch"
        default: nil
        }
    }

    /// Only while the watch's half is on its way: a face itself is there in a moment.
    private func stop(_ step: FacesModel.Step) -> (() -> Void)? {
        switch step {
        case .moving, .waitingForWatch: { book.stopFace() }
        default: nil
        }
    }
}
