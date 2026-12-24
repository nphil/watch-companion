import EventKit
import Foundation
import Observation
import WatchLink

/// The iPhone's calendar: whether the watch gets it, and reading it when the watch asks.
@MainActor
@Observable
final class PhoneCalendar {
    static let shared = PhoneCalendar()
    private nonisolated static let key = "calendar"

    private(set) var isOn = UserDefaults.standard.bool(forKey: PhoneCalendar.key)
    /// Switched on, but not allowed in iOS's settings.
    private(set) var isRefused = false

    private init() { refresh() }

    /// Switching on asks iOS for the calendar.
    func set(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.key)
        Task {
            if on { await Self.askAccess() }
            refresh()
        }
    }

    /// Also for when the page appears: what is allowed can be changed in iOS's settings.
    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        isRefused = isOn && status != .fullAccess && status != .notDetermined
    }

    @concurrent
    private static func askAccess() async {
        _ = try? await EKEventStore().requestFullAccessToEvents()
    }

    /// The next event of the coming day that has a time, under the same conditions.
    nonisolated static func next(after now: Date = .now) -> (minuteOfDay: Int, title: String)? {
        let day = CalendarRequest(id: 0, from: now, to: now + 24 * 3600, maxEvents: 0, titleBytes: 0, placeBytes: 0, notesBytes: 0)
        guard let next = events(for: day).filter({ !$0.isAllDay && $0.start >= now }).min(by: { $0.start < $1.start }) else { return nil }
        let time = Calendar.current.dateComponents([.hour, .minute], from: next.start)
        return ((time.hour ?? 0) * 60 + (time.minute ?? 0), next.title)
    }

    /// What the watch gets for its request: nothing when switched off or not allowed.
    nonisolated static func events(for request: CalendarRequest) -> [CalendarEvent] {
        guard UserDefaults.standard.bool(forKey: key),
              EKEventStore.authorizationStatus(for: .event) == .fullAccess, request.from < request.to else { return [] }
        let store = EKEventStore()
        let wanted = store.predicateForEvents(withStart: request.from, end: request.to, calendars: nil)
        return store.events(matching: wanted).map {
            CalendarEvent(title: $0.title ?? "", place: $0.location ?? "", notes: $0.notes ?? "", start: $0.startDate,
                          end: $0.endDate, isAllDay: $0.isAllDay)
        }
    }
}
