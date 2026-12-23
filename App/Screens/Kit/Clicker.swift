import CoreHaptics
import Foundation
import ScreenData

/// Clicks under a finger that moves along something: single hard taps, made ahead so that each comes with its step.
@MainActor
final class Clicker {
    static let shared = Clicker()

    private var engine: CHHapticEngine?
    private var players: [Click: any CHHapticPatternPlayer] = [:]
    private var last = 0.0

    /// Call when a finger lands: the engine needs longer to start than the finger for the first step.
    func wake() {
        if engine == nil { make() }
        engine?.start(completionHandler: nil)
    }

    /// One that follows too closely to be felt by itself is left out.
    func play(_ click: Click) {
        let now = ProcessInfo.processInfo.systemUptime
        guard click == .end || now - last > 0.028 else { return }
        last = now
        try? players[click]?.start(atTime: CHHapticTimeImmediate)
    }

    private func make() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, let engine = try? CHHapticEngine() else { return }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        // iOS has started its haptics anew: ours are gone with it. It says so on a thread of its own.
        engine.resetHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.forget() }
        }
        self.engine = engine
        // Strength, then hardness: a step is short and dry, a mark heavier, an end dull like a stop.
        players[.step] = tap(0.75, 0.8, on: engine)
        players[.mark] = tap(1, 0.6, on: engine)
        players[.end] = tap(1, 0.3, on: engine)
    }

    private func tap(_ strength: Float, _ hardness: Float, on engine: CHHapticEngine) -> (any CHHapticPatternPlayer)? {
        let tap = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: strength),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: hardness),
        ], relativeTime: 0)
        return (try? CHHapticPattern(events: [tap], parameters: [])).flatMap { try? engine.makePlayer(with: $0) }
    }

    private func forget() {
        (engine, players) = (nil, [:])
    }
}
