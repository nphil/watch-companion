import Foundation
import WatchLink

/// The app's watch face on the watch, as the link reaches it.
public protocol FaceHands: Sendable {
    /// Writes its options: an app that runs hears of it at once. False when the watch did not keep them, or is not there.
    func tellApp(id: String, _ options: [String: String]) async -> Bool
    /// The texts among them. Nil without an answer.
    func options(ofApp id: String) async -> [String: String]?
    /// Says that there is news for it: it asks for that then, if it runs. False when the watch did not take this.
    func wakeApp(id: String, by way: WakeWay) async -> Bool
}

/// What came of handing a face over (`FORMAT.md` in the notes repository, "At once").
public enum FaceHandover: Equatable, Sendable {
    /// The watch takes none, whichever way. It gets the face when it asks.
    case refused
    /// The watch keeps it and does not show it yet: the app's watch face is not the one it runs, or it sleeps.
    case kept
    case shown
}

extension FaceShelf {
    private static let face = "face", shown = "shown"

    /// Hands the chosen face over without waiting to be asked: into the options of the watch face, and where the watch does
    /// not take that, by telling it to ask now. `moved` hears the share that is done, `said` what the watch made of each
    /// way, for the journal. Nil when there is nothing to hand over, or the task was cancelled.
    public func handOver(to hands: any FaceHands, app: String, values: FaceValues, patience: Duration = .seconds(5),
                         pause: Duration = .milliseconds(300), said: @Sendable (String) async -> Void = { _ in },
                         moved: @Sendable (Double) async -> Void) async -> FaceHandover? {
        guard let parcel = parcel(values: values) else { return nil }
        await moved(0.1)
        let isKept = await hands.tellApp(id: app, [Self.face: parcel.text])
        guard !Task.isCancelled else { return nil }
        guard isKept else {
            return await knock(on: hands, app: app, face: parcel.name, patience: patience, pause: pause, said: said, moved: moved)
        }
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
            guard let shown = options[Self.shown] else {
                await said("options: an older watch face")
                return await knock(on: hands, app: app, face: parcel.name, patience: patience, pause: pause, said: said, moved: moved)
            }
            if shown == parcel.name {
                shows(shown)
                return .shown
            }
        }
    }

    /// Tells the watch face that there is news, by each way there is until one gets through. It asks then and gets the
    /// face. That it shows it, it says when it asks the next time: so it is told once more.
    private func knock(on hands: any FaceHands, app: String, face: String, patience: Duration, pause: Duration,
                       said: @Sendable (String) async -> Void, moved: @Sendable (Double) async -> Void) async -> FaceHandover? {
        let clock = ContinuousClock()
        /// It asks within `patience`. Nil when it does not, else after how long.
        func question(since asked: Date?) async -> Duration? {
            let start = clock.now
            while status.asked == asked {
                guard start.duration(to: clock.now) < patience, !Task.isCancelled else { return nil }
                try? await Task.sleep(for: pause / 3)
            }
            return start.duration(to: clock.now)
        }
        for (i, way) in WakeWay.allCases.enumerated() {
            await moved(0.2 + 0.2 * Double(i))
            let before = status.asked, isTaken = await hands.wakeApp(id: app, by: way)
            guard !Task.isCancelled else { return nil }
            guard isTaken else {
                await said("\(way.rawValue): not taken")
                continue
            }
            guard let wait = await question(since: before) else {
                guard !Task.isCancelled else { return nil }
                await said("\(way.rawValue): taken, no question came")
                continue
            }
            await said("\(way.rawValue): asked after \(wait.formatted(.units(allowed: [.milliseconds])))")
            await moved(0.7)
            for turn in 1...3 where isUnderWay(face) {
                // It stores the face first and draws it a moment later.
                try? await Task.sleep(for: pause * 4)
                let before = status.asked
                guard !Task.isCancelled, await hands.wakeApp(id: app, by: way) else { break }
                await moved(0.7 + 0.08 * Double(turn))
                _ = await question(since: before)
            }
            guard !Task.isCancelled else { return nil }
            return isUnderWay(face) ? .kept : .shown
        }
        return .refused
    }

    /// The watch did not say yet that it shows this one.
    private func isUnderWay(_ face: String) -> Bool { parcel()?.name == face }

    /// Asks what the watch shows by now, after a face was only kept there.
    public func look(by hands: any FaceHands, app: String) async {
        if let shown = await hands.options(ofApp: app)?[Self.shown], shown == parcel()?.name { shows(shown) }
    }
}
