import Foundation
import Glance
import Security

/// Hands the newest readings and the look from the app to its widgets, through items of the Keychain that both may read:
/// readable once the phone was unlocked, never leaving this phone. An app group would need a step at Apple by hand.
enum GlanceStore {
    private static func item(_ name: String) -> [String: Any] {
        var item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "glance",
                                   kSecAttrAccount as String: name]
        if let group = Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String {
            item[kSecAttrAccessGroup as String] = group
        }
        return item
    }

    static func read() -> Glance? { read("newest").flatMap(Glance.init) }

    /// Nil takes it away. Anything but `errSecSuccess` is why it did not work.
    @discardableResult
    static func write(_ glance: Glance?) -> OSStatus { write(glance?.data, as: "newest") }

    static func read(_ name: String) -> Data? {
        var query = item(name)
        query[kSecReturnData as String] = true
        var found: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    @discardableResult
    static func write(_ data: Data?, as name: String) -> OSStatus {
        let item = item(name)
        guard let data else {
            let removed = SecItemDelete(item as CFDictionary)
            return removed == errSecItemNotFound ? errSecSuccess : removed
        }
        // Changed in place: a widget that reads just then must not find it missing.
        let changed = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard changed == errSecItemNotFound else { return changed }
        var new = item
        new[kSecValueData as String] = data
        new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil)
    }
}
