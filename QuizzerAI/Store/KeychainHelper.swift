import Foundation
import Security
import os

/// Lightweight Keychain wrapper for small integer/string values.
/// Used for the free-card counter so it survives app reinstalls and
/// resists casual manipulation via UserDefaults editors.
enum KeychainHelper {

    // MARK: - Integer

    /// Stores as fixed-width Int32 (4 bytes) regardless of platform pointer size.
    /// Ensures Keychain data is portable if Apple ever ships a new architecture.
    static func getInt(forKey key: String) -> Int? {
        guard let data = getData(forKey: key) else { return nil }
        guard data.count == MemoryLayout<Int32>.size else { return nil }
        // loadUnaligned: Data makes no alignment guarantee — .load(as:) performs an
        // aligned load and can produce UB on unaligned buffers. loadUnaligned performs
        // a safe byte-by-byte copy regardless of buffer start address (iOS 16+).
        let i32 = data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        return Int(i32)
    }

    static func setInt(_ value: Int, forKey key: String) {
        var v = Int32(clamping: value)
        let data = Data(bytes: &v, count: MemoryLayout<Int32>.size)
        setData(data, forKey: key)
    }

    // MARK: - Bool

    /// Stored as a single byte: 0x00 = false, 0x01 = true.
    static func getBool(forKey key: String) -> Bool? {
        guard let data = getData(forKey: key),
              data.count == 1 else { return nil }
        return data[0] != 0
    }

    static func setBool(_ value: Bool, forKey key: String) {
        let byte: UInt8 = value ? 1 : 0
        setData(Data([byte]), forKey: key)
    }

    // MARK: - Double

    /// Stores as fixed-width IEEE 754 Double (8 bytes) — used for Unix timestamps.
    static func getDouble(forKey key: String) -> Double? {
        guard let data = getData(forKey: key),
              data.count == MemoryLayout<Double>.size else { return nil }
        // loadUnaligned: same alignment-safety reasoning as getInt above.
        return data.withUnsafeBytes { $0.loadUnaligned(as: Double.self) }
    }

    static func setDouble(_ value: Double, forKey key: String) {
        var v = value
        let data = Data(bytes: &v, count: MemoryLayout<Double>.size)
        setData(data, forKey: key)
    }

    // MARK: - String

    /// Stores as UTF-8 encoded data. Returns nil if the stored bytes are not valid UTF-8.
    static func getString(forKey key: String) -> String? {
        guard let data = getData(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setString(_ value: String, forKey key: String) {
        guard let data = value.data(using: .utf8) else { return }
        setData(data, forKey: key)
    }

    // MARK: - Remove

    /// Removes a Keychain item. Safe to call if the item does not exist.
    static func remove(forKey key: String) {
        // kSecAttrSynchronizable must match the value used at write time so that
        // SecItemDelete targets the correct item. Without it the delete query may
        // silently miss the non-synchronised item if an iCloud copy also exists.
        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          key,
            kSecAttrSynchronizable as String:   kCFBooleanFalse as Any
        ]
        let status = SecItemDelete(query as CFDictionary)
        // errSecItemNotFound is expected (item already absent) — not a real error.
        // Any other failure (e.g. errSecInteractionNotAllowed while device is locked)
        // is worth surfacing so the free-card counter doesn't silently persist.
        if status != errSecSuccess && status != errSecItemNotFound {
            log.warning("Keychain SecItemDelete failed for key '\(key, privacy: .public)': OSStatus \(status, privacy: .public)")
        }
    }

    // MARK: - Raw Data (private)

    /// Service name scopes all items to this app, preventing key collisions if
    /// another app on the same device uses the same account string.
    private static let service = "com.quizzerai.store"

    private static let log = Logger(subsystem: "com.quizzerai", category: "Keychain")

    private static func getData(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          key,
            kSecReturnData as String:           true,
            kSecMatchLimit as String:           kSecMatchLimitOne,
            // Explicitly opt out of iCloud Keychain sync. Without this flag the
            // default behaviour is OS-version-dependent and a device with iCloud
            // Keychain enabled can return a cloud copy that disagrees with the
            // locally-written value (e.g. a free-card counter from a prior install).
            kSecAttrSynchronizable as String:   kCFBooleanFalse as Any
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func setData(_ data: Data, forKey key: String) {
        // Try update first — faster than delete+add when the item exists.
        // kSecAttrSynchronizable must be included in the search query so that
        // SecItemUpdate targets the non-synchronised item we wrote (not a cloud copy).
        let query: [String: Any] = [
            kSecClass as String:                kSecClassGenericPassword,
            kSecAttrService as String:          service,
            kSecAttrAccount as String:          key,
            kSecAttrSynchronizable as String:   kCFBooleanFalse as Any
        ]
        // kSecAttrAccessible is included in attrs for documentation intent, but note the
        // Apple platform limitation: SecItemUpdate SILENTLY IGNORES kSecAttrAccessible
        // on existing items — the accessibility class of a Keychain item is immutable
        // after creation. To change accessibility you must delete the old item and
        // re-add it with the new class. For QuizzerAI this is a non-issue in practice
        // because all items are first written by the current code with the correct
        // kSecAttrAccessibleAfterFirstUnlock class. If a future migration needs to
        // change the accessibility class, use remove(forKey:) + setData(_:forKey:).
        let attrs: [String: Any] = [
            kSecValueData as String:      data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)

        if updateStatus == errSecItemNotFound {
            // kSecAttrAccessibleAfterFirstUnlock: item survives device lock, so
            // BackgroundProcessor can read keychain values during BGProcessingTask
            // execution (device may be locked but has been unlocked at least once).
            // kSecAttrSynchronizable: false — keep all QuizzerAI counters local-only;
            // iCloud sync would let a user on another device share (or corrupt) quota.
            var addQuery = query
            addQuery[kSecValueData as String]      = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                log.warning("Keychain SecItemAdd failed for key '\(key, privacy: .public)': OSStatus \(addStatus, privacy: .public)")
            }
        } else if updateStatus != errSecSuccess {
            log.warning("Keychain SecItemUpdate failed for key '\(key, privacy: .public)': OSStatus \(updateStatus, privacy: .public)")
        }
    }
}
