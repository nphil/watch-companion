import AlarmKit
import AppCore
import AVFAudio
import Diagnostics
import Observation
import struct SwiftUI.Color
import UIKit
import UserNotifications

/// Rings this iPhone while the watch looks for it. The app's own tone sounds on silent and in a Focus, and needs no
/// permission. Beside it stands an alarm, which rings from the iPhone's own speaker whatever else it plays to and has its
/// Stop on the Lock Screen, or without that permission a notification to tap. One ring at a time, until the watch or the
/// person ends it, and never longer than its time.
@MainActor
@Observable
final class Ringer {
    static let shared = Ringer()
    nonisolated static let notification = "ring"
    /// Made by `tools/make_ring_sound.py`. iOS plays at most 30 s of a notification's sound.
    private static let sound = "Ring.wav", soundSeconds = 29
    private static let hasRung = "watchHasRung"
    private static let testSeconds = 6

    /// The seconds asked for, while it rings.
    private var ringing: Int?
    @ObservationIgnored private var tone: AVAudioPlayer?
    /// Its alarm. None while a notification stands beside the tone.
    @ObservationIgnored private var alarm: UUID?
    @ObservationIgnored private var isSettingAlarm = false
    @ObservationIgnored private var hasBegunInFront = false
    @ObservationIgnored private var end: Task<Void, Never>?
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var time = UIBackgroundTaskIdentifier.invalid

    var isRinging: Bool { ringing != nil }

    private init() {
        // iOS stops the tone while an alarm or a call sounds.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                               queue: .main) { [weak self] news in
            let kind = news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard kind == AVAudioSession.InterruptionType.ended.rawValue else { return }
            MainActor.assumeIsolated { self?.goOn() }
        }
    }

    /// The watch looks for this iPhone.
    func ring(seconds wanted: Int, as name: String) {
        UserDefaults.standard.set(true, forKey: Self.hasRung)
        begin(seconds: PhoneRing.seconds(wanted), titled: name)
        askIfDue(isInFront: UIApplication.shared.applicationState == .active)
    }

    /// The same for a moment, to hear that it gets through.
    func test() {
        UserDefaults.standard.set(true, forKey: Self.hasRung)
        askIfDue(isInFront: true)
        begin(seconds: Self.testSeconds, titled: "Find iPhone")
    }

    private func begin(seconds: Int, titled name: String) {
        if ringing == nil { hasBegunInFront = UIApplication.shared.applicationState == .active }
        ringing = seconds
        count(seconds)
        let way = PhoneRing.way(Self.permission)
        let sounds = playTone()
        let volume = Int((AVAudioSession.sharedInstance().outputVolume * 100).rounded())
        note("Watch rings the iPhone, \(seconds) s, \(way.rawValue), \(sounds ? "tone at volume \(volume) %" : "no tone")")
        switch way {
        case .alarm:
            removeNotification()
            // One that still sounds only gets its time again. The person's Stop takes it away.
            if let alarm, isSettingAlarm || Self.isThere(alarm) { break }
            setAlarm(titled: name)
        case .notification:
            notify(titled: name, isSilent: sounds)
        }
    }

    func stop(by end: PhoneRing.End) {
        guard let seconds = ringing else { return }
        var end = end
        if let alarm {
            if !isSettingAlarm, !Self.isThere(alarm) { end = .person }
            Self.remove(alarm)
        }
        endTone()
        // At the end of its time a notification whose sound is over stays, to be tapped.
        if end != .time || seconds < Self.soundSeconds { removeNotification() }
        note("Ring: stopped by \(end.rawValue)")
        (ringing, alarm, isSettingAlarm) = (nil, nil, false)
        self.end?.cancel()
        following?.cancel()
        releaseTime()
    }

    /// The app is in front. Whoever opened it while it rang has found the iPhone.
    func cameInFront() {
        if isRinging, !hasBegunInFront { stop(by: .person) }
        askIfDue(isInFront: true)
    }

    /// The app sets no other alarms: whatever an earlier run left must not ring now.
    func cleanUp() {
        for alarm in (try? AlarmManager.shared.alarms) ?? [] { Self.remove(alarm.id) }
    }

    /// Asked in context: in front, after the watch has rung this iPhone.
    private func askIfDue(isInFront: Bool) {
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

    /// Ends the ring after its time, or when iOS takes the background time back: nothing stays ringing. A tone that plays
    /// keeps the app awake by itself.
    private func count(_ seconds: Int) {
        if time == .invalid {
            time = UIApplication.shared.beginBackgroundTask(withName: "Ring the iPhone") { [self] in
                // iOS calls this on the main thread, and suspends the app soon after it returns.
                MainActor.assumeIsolated {
                    if tone?.isPlaying != true { stop(by: .time) }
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

    // MARK: Tone

    /// As loud as the iPhone's volume allows: no app may raise that. False when iOS plays none.
    private func playTone() -> Bool {
        if tone?.isPlaying == true { return true }
        do {
            // From the background iOS starts only what mixes with other sounds; those get quieter meanwhile.
            try AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true)
            guard let file = Bundle.main.url(forResource: Self.sound, withExtension: nil) else { return false }
            let player = try AVAudioPlayer(contentsOf: file)
            player.numberOfLoops = -1
            tone = player
            return player.play()
        } catch {
            note("Ring: no tone, \(Self.code(error))", .problem)
            return false
        }
    }

    private func endTone() {
        guard let tone else { return }
        tone.stop()
        self.tone = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// What had interrupted the tone is over. Was that its own alarm, someone stopped it.
    private func goOn() {
        guard isRinging else { return }
        if let alarm, !isSettingAlarm, !Self.isThere(alarm) { stop(by: .person) } else { _ = playTone() }
    }

    // MARK: Alarm

    private func setAlarm(titled name: String) {
        let id = UUID()
        (alarm, isSettingAlarm) = (id, true)
        Task {
            do {
                try await Self.schedule(id, titled: name)
                // Stopped while it was being set: it must not ring after all.
                guard alarm == id else { return Self.remove(id) }
                isSettingAlarm = false
                follow(id)
            } catch {
                note("Ring: alarm not set, \(Self.code(error))", .problem)
                guard alarm == id else { return }
                (alarm, isSettingAlarm) = (nil, false)
                notify(titled: name, isSilent: tone?.isPlaying == true)
            }
        }
    }

    /// The alarm's own Stop ends the tone, too.
    private func follow(_ id: UUID) {
        following?.cancel()
        following = Task {
            for await alarms in AlarmManager.shared.alarmUpdates {
                guard !Task.isCancelled, alarm == id else { return }
                if !alarms.contains(where: { $0.id == id }) { return stop(by: .person) }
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

    // MARK: Notification

    /// The same identifier again replaces the notification and plays its sound from the start.
    private func notify(titled name: String, isSilent: Bool) {
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return note("Ring: notifications not allowed", .problem) }
            let content = UNMutableNotificationContent()
            content.title = name
            content.body = "Find iPhone"
            if !isSilent { content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: Self.sound)) }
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

    private static func code(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    private func note(_ text: String, _ level: LogLevel = .normal) { LinkModel.shared.journal.note(text, level) }
}

private struct NoMetadata: AlarmMetadata {}
