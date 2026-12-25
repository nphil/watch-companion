import Foundation

/// The options of an app on the watch, as the link reaches them.
public protocol FaceHands: Sendable {
    /// Writes them: an app that runs hears of it at once. False when the watch did not keep them, or is not there.
    func tellApp(id: String, _ options: [String: String]) async -> Bool
    /// The texts among them. Nil without an answer.
    func options(ofApp id: String) async -> [String: String]?
}

/// What came of handing a face over (`FORMAT.md` in the notes repository, "At once").
public enum FaceHandover: Equatable, Sendable {
    /// The watch takes none this way, or its watch face is too old for it. It gets the face when it asks.
    case refused
    /// The watch keeps it and does not show it yet: the app's watch face is not the one it runs, or it sleeps.
    case kept
    case shown
}

extension FaceShelf {
    private static let face = "face", shown = "shown"

    /// Hands the chosen face over without waiting to be asked. `moved` hears the share that is done. Nil when there is
    /// nothing to hand over, or the task was cancelled.
    public func handOver(to hands: any FaceHands, app: String, values: FaceValues, patience: Duration = .seconds(5),
                         pause: Duration = .milliseconds(300),
                         moved: @Sendable (Double) async -> Void) async -> FaceHandover? {
        guard let parcel = parcel(values: values) else { return nil }
        await moved(0.15)
        let isKept = await hands.tellApp(id: app, [Self.face: parcel.text])
        guard !Task.isCancelled else { return nil }
        guard isKept else { return .refused }
        gave(parcel)
        let clock = ContinuousClock(), start = clock.now
        while true {
            let spent = start.duration(to: clock.now) / patience
            guard spent < 1 else { return .kept }
            await moved(0.6 + 0.35 * spent)
            try? await Task.sleep(for: pause)
            let options = await hands.options(ofApp: app)
            guard !Task.isCancelled else { return nil }
            guard let options else { continue }
            guard let shown = options[Self.shown] else { return .refused }
            if shown == parcel.name {
                shows(shown)
                return .shown
            }
        }
    }

    /// Asks what the watch shows by now, after a face was only kept there.
    public func look(by hands: any FaceHands, app: String) async {
        if let shown = await hands.options(ofApp: app)?[Self.shown], shown == parcel()?.name { shows(shown) }
    }
}
