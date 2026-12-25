import Foundation
import Observation
import SwiftUI
import Synchronization

/// The clock and the two themes in use, one for light and one for dark. Every colour of the app comes from here, so
/// whatever asked for one is drawn again when another theme is chosen.
final class Look: Observable, Sendable {
    struct Choice: Codable, Equatable, Sendable {
        var clock = "atelier"
        var light = "dawn"
        var dark = "rosepine"
    }

    static let shared = Look()

    private struct State {
        var choice: Choice
        var colors: [Color]

        init(_ choice: Choice) {
            self.choice = choice
            let (light, dark) = Look.themes(choice)
            colors = Theme.Role.allCases.map { Color(light.hex($0), dark.hex($0)) }
        }
    }

    private let state: Mutex<State>
    private let registrar = ObservationRegistrar()
    /// A widget runs beside the app and gets the choice through the Keychain (`GlanceStore`).
    private static let isWidget = Bundle.main.bundlePath.hasSuffix(".appex")
    private static let key = "look"

    private init() { state = Mutex(State(Self.stored)) }

    var choice: Choice {
        registrar.access(self, keyPath: \.choice)
        return state.withLock(\.choice)
    }

    var light: Theme { Self.themes(choice).light }
    var dark: Theme { Self.themes(choice).dark }
    /// The one that shows now. Ask in `body`: only then it is asked again when another is chosen.
    func theme(_ scheme: ColorScheme) -> Theme { scheme == .dark ? dark : light }

    func color(_ role: Theme.Role) -> Color {
        registrar.access(self, keyPath: \.choice)
        return state.withLock { $0.colors[role.rawValue] }
    }

    func use(_ new: Choice) {
        guard take(new), let data = try? JSONEncoder().encode(new) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
        GlanceStore.write(data, as: Self.key)
    }

    /// Reads it again: an app that iOS started before the iPhone was first unlocked could not.
    func reload() { take(Self.stored) }

    @discardableResult
    private func take(_ new: Choice) -> Bool {
        guard new != state.withLock(\.choice) else { return false }
        registrar.withMutation(of: self, keyPath: \.choice) { state.withLock { $0 = State(new) } }
        return true
    }

    private static func themes(_ choice: Choice) -> (light: Theme, dark: Theme) {
        let usual = Choice()
        return (Theme.named(choice.light) ?? Theme.named(usual.light)!, Theme.named(choice.dark) ?? Theme.named(usual.dark)!)
    }

    private static var stored: Choice {
        #if DEBUG
        // `-look disco,butter,neon` for the pictures.
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "-look"), arguments.indices.contains(i + 1) {
            let ids = arguments[i + 1].split(separator: ",").map(String.init)
            if ids.count == 3 { return Choice(clock: ids[0], light: ids[1], dark: ids[2]) }
        }
        #endif
        let data = isWidget ? GlanceStore.read(key) : UserDefaults.standard.data(forKey: key)
        return data.flatMap { try? JSONDecoder().decode(Choice.self, from: $0) } ?? Choice()
    }
}
