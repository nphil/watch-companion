import Foundation
import Glance
import ScreenData
import Security
import WidgetKit

/// Hands the widgets the newest readings, wherever the app is awake anyway. iOS allows a widget only so many reloads a
/// day, so `Glance.step` says which ones are worth one.
@MainActor
final class Glances {
    static let shared = Glances()

    private let link = LinkModel.shared
    /// What the widgets show.
    private var shown: Glance?
    private var isLoaded = false
    /// The level the watch said last, on its clock.
    private var battery: Glance.Reading?
    private var made = Date.distantPast
    private var work: Task<Void, Never>?
    private var isAskedAgain = false
    private var later: Task<Void, Never>?

    /// Between two looks into the stored data when nothing says that there is more.
    private static let pause: TimeInterval = 5 * 60

    func heard(battery percent: Int) {
        battery = Glance.Reading(percent, at: Self.now)
        refresh()
    }

    /// `isNew`: there is certainly something new, or the app is about to leave.
    func refresh(isNew: Bool = false) {
        guard link.watchID != nil, isNew || Date.now.timeIntervalSince(made) >= Self.pause else { return }
        guard work == nil else {
            isAskedAgain = isAskedAgain || isNew
            return
        }
        work = Task {
            await withBackgroundTime("Widgets") { await Glances.shared.show() }
            work = nil
            if isAskedAgain {
                isAskedAgain = false
                refresh(isNew: true)
            }
        }
    }

    /// The watch was removed.
    func clear() {
        later?.cancel()
        (shown, isLoaded, battery, made) = (nil, true, nil, .distantPast)
        GlanceStore.write(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// What is known right now. Nil without a watch or before its first reading.
    func newest() async -> Glance? {
        guard let watch = link.watchID, await link.homeSource() != nil else { return nil }
        if !isLoaded { (shown, isLoaded) = (GlanceStore.read(), true) }
        // A level heard before this start of the app counts until there is a newer one.
        let level = battery ?? shown?.battery.map { Glance.Reading($0.percent, at: $0.minute) }
        let offset = TimeZone.current.secondsFromGMT()
        let glance = await link.read { try Glance(Pages(store: $0, phoneOffset: offset), battery: level) } ?? nil
        return link.watchID == watch ? glance : nil
    }

    private func show() async {
        made = .now
        guard var new = await newest(), !Task.isCancelled else { return }
        later?.cancel()
        switch Glance.step(from: shown, to: new, now: .now) {
        case .rest: break
        case .wait(let time):
            // Where iOS puts the app to sleep first, its next waking does it.
            later = Task {
                try? await Task.sleep(for: .seconds(time.timeIntervalSinceNow + 1))
                if !Task.isCancelled { refresh(isNew: true) }
            }
        case .show(let kinds):
            new.written = .now
            let result = GlanceStore.write(new)
            guard result == errSecSuccess else {
                link.journal.note("Widgets: the Keychain said \(result)", .problem)
                return
            }
            shown = new
            for kind in kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue) }
            link.journal.note("Widgets: \(kinds.map(\.rawValue).sorted().joined(separator: ", "))", .detail)
        }
    }

    static var now: Double {
        Clock.minute(Int(Date.now.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT())
    }
}
