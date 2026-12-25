import AppCore
import Foundation
import Security
import UIKit
import UserNotifications

/// Runs `work` while iOS lets the app finish it in the background, and cancels it when that time runs out. `atItsEnd` is
/// for what has to be done before the app sleeps then; it has no more than a moment.
@MainActor
func withBackgroundTime(_ name: String, atItsEnd: (@Sendable () -> Void)? = nil,
                        _ work: @escaping @Sendable () async -> Void) async {
    let time = BackgroundTime()
    let task = Task { await work() }
    time.id = UIApplication.shared.beginBackgroundTask(withName: name) {
        task.cancel()
        atItsEnd?()
        // iOS calls this on the main thread, and suspends the app soon after it returns.
        MainActor.assumeIsolated { time.end() }
    }
    if time.id == .invalid { atItsEnd?() }  // no time at all
    await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    time.end()
}

@MainActor
private final class BackgroundTime {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// What a command of Home Assistant does on this phone.
struct PhoneHands: CommandHands {
    func notify(id: String, title: String?, body: String) async -> Bool {
        await LinkModel.shared.notices.tell(title: title ?? "Home Assistant", body)
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }
        let content = UNMutableNotificationContent()
        content.title = title ?? "Home Assistant"
        content.body = body
        content.sound = .default
        return (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))) != nil
    }

    func ringWatch() async -> Bool { await LinkModel.shared.ringWatch() }
    func syncWatch() async -> Bool { await LinkModel.shared.syncNow() }
}

/// Shows notifications also while the app is open. On the main actor: after the answer iOS goes on with the app's screen on
/// the thread it came on, and ends an app where that is another one.
@MainActor
final class NotificationPresenter: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == Ringer.notification else { return }
        Ringer.shared.stop(by: .person)
    }
}

/// Secrets in the Keychain: readable in the background once the phone was unlocked, and never leaving this phone.
struct Keychain: Vault {
    struct Failure: Error {
        let status: OSStatus
    }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app",
         kSecAttrAccount as String: key]
    }

    func data(for key: String) -> Data? {
        var query = query(key)
        query[kSecReturnData as String] = true
        var found: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    func set(_ data: Data?, for key: String) throws {
        let removed = SecItemDelete(query(key) as CFDictionary)
        guard removed == errSecSuccess || removed == errSecItemNotFound else { throw Failure(status: removed) }
        guard let data else { return }
        var item = query(key)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure(status: added) }
    }
}

struct Settings: Vault {
    func data(for key: String) -> Data? { UserDefaults.standard.data(forKey: key) }
    func set(_ data: Data?, for key: String) { UserDefaults.standard.set(data, forKey: key) }
}
