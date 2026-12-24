import AlarmKit
import AppCore
import Diagnostics
import struct SwiftUI.Color
import UIKit
import UserNotifications

/// Rings this iPhone while the watch looks for it: with an alarm, which iOS sounds on silent and in a Focus too, or
/// without that permission with a notification and a long sound. One ring at a time, for as long as the watch asks,
/// and never longer than iOS lets the app run to end it.
@MainActor
final class Ringer {
    static let shared = Ringer()
    nonisolated static let notification = "ring"
    /// Made by `tools/make_ring_sound.py`. iOS plays at most 30 s of a notification's sound.
    private static let sound = "Ring.wav", soundSeconds = 29
    private static let hasRung = "watchHasRung"

    /// The seconds asked for, while it rings.
    private var ringing: Int?
    /// Its alarm. None while a notification rings.
    private var alarm: UUID?
    private var isSettingAlarm = false
    private var end: Task<Void, Never>?
    private var time = UIBackgroundTaskIdentifier.invalid

    func ring(seconds wanted: Int, as name: String) {
        let seconds = PhoneRing.seconds(wanted)
        let way = PhoneRing.way(Self.permission)
        UserDefaults.standard.set(true, forKey: Self.hasRung)
        note("Watch rings the iPhone, \(seconds) s, \(way.rawValue)")
        ringing = seconds
        count(seconds)
        switch way {
        case .alarm:
            removeNotification()
            // One that still sounds only gets its time again. The person's Stop takes it away.
            if let alarm, isSettingAlarm || Self.isThere(alarm) { break }
            setAlarm(titled: name)
        case .notification:
            notify(titled: name)
        }
        askIfDue(isInFront: UIApplication.shared.applicationState == .active)
    }

    func stop(by end: PhoneRing.End) {
        guard let seconds = ringing else { return }
        var end = end
        if let alarm {
            if !isSettingAlarm, !Self.isThere(alarm) { end = .person }
            Self.remove(alarm)
        }
        // At the end of its time a notification whose sound is over stays, to be tapped.
        if end != .time || seconds < Self.soundSeconds { removeNotification() }
        note("Ring: stopped by \(end.rawValue)")
        (ringing, alarm, isSettingAlarm) = (nil, nil, false)
        self.end?.cancel()
        releaseTime()
    }

    /// The app sets no other alarms: whatever an earlier run left must not ring now.
    func cleanUp() {
        for alarm in (try? AlarmManager.shared.alarms) ?? [] { Self.remove(alarm.id) }
    }

    /// Asked in context: in front, after the watch has rung this iPhone.
    func askIfDue(isInFront: Bool) {
        let hasRung = UserDefaults.standard.bool(forKey: Self.hasRung)
        guard PhoneRing.shouldAsk(Self.permission, hasRung: hasRung, isInFront: isInFront) else { return }
        Task {
            do {
                let answer = try await AlarmManager.shared.requestAuthorization()
                note("Ring: alarms \(answer == .authorized ? "allowed" : "refused")")
            } catch {
                note("Ring: alarm permission, \(Self.code(error))", .problem)
            }
        }
    }

    /// Ends the ring after its time, or when iOS takes the background time back: nothing stays ringing.
    private func count(_ seconds: Int) {
        if time == .invalid {
            time = UIApplication.shared.beginBackgroundTask(withName: "Ring the iPhone") { [self] in
                // iOS calls this on the main thread, and suspends the app soon after it returns.
                MainActor.assumeIsolated {
                    stop(by: .time)
                    releaseTime()
                }
            }
        }
        end?.cancel()
        end = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { stop(by: .time) }
        }
    }

    private func releaseTime() {
        guard time != .invalid else { return }
        UIApplication.shared.endBackgroundTask(time)
        time = .invalid
    }

    private func setAlarm(titled name: String) {
        let id = UUID()
        (alarm, isSettingAlarm) = (id, true)
        Task {
            do {
                try await Self.schedule(id, titled: name)
                // Stopped while it was being set: it must not ring after all.
                if alarm == id { isSettingAlarm = false } else { Self.remove(id) }
            } catch {
                note("Ring: alarm not set, \(Self.code(error))", .problem)
                guard alarm == id else { return }
                (alarm, isSettingAlarm) = (nil, false)
                notify(titled: name)
            }
        }
    }

    /// An alarm for right now, a moment ahead so that it is not already past. It shows only the alert with iOS's Stop.
    private nonisolated static func schedule(_ id: UUID, titled name: String) async throws {
        let alert = AlarmPresentation.Alert(title: "\(name)")
        let attributes = AlarmAttributes<NoMetadata>(presentation: AlarmPresentation(alert: alert),
                                                     tintColor: .accentColor)
        _ = try await AlarmManager.shared.schedule(id: id, configuration: AlarmManager.AlarmConfiguration<NoMetadata>
            .alarm(schedule: .fixed(.now.addingTimeInterval(1)), attributes: attributes))
    }

    /// The same identifier again replaces the notification and plays its sound from the start.
    private func notify(titled name: String) {
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return note("Ring: notifications not allowed", .problem) }
            let content = UNMutableNotificationContent()
            content.title = name
            content.body = "Find iPhone"
            content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: Self.sound))
            guard ringing != nil else { return }
            do {
                try await center.add(UNNotificationRequest(identifier: Self.notification, content: content, trigger: nil))
            } catch {
                return note("Ring: notification, \(Self.code(error))", .problem)
            }
            if ringing == nil { removeNotification() }
        }
    }

    private func removeNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notification])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notification])
    }

    private static var permission: PhoneRing.Permission {
        switch AlarmManager.shared.authorizationState {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .refused
        }
    }

    /// Unknown counts as there: then it is stopped, not set twice.
    private static func isThere(_ id: UUID) -> Bool {
        (try? AlarmManager.shared.alarms)?.contains { $0.id == id } ?? true
    }

    /// One that rings is stopped, one still to ring is cancelled; the call that does not fit fails, harmlessly.
    private static func remove(_ id: UUID) {
        try? AlarmManager.shared.stop(id: id)
        try? AlarmManager.shared.cancel(id: id)
    }

    private static func code(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    private func note(_ text: String, _ level: LogLevel = .normal) { LinkModel.shared.journal.note(text, level) }
}

private struct NoMetadata: AlarmMetadata {}
