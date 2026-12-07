import Testing
import Foundation
@testable import QuizzerAI

// MARK: - KeychainHelper Unit Tests
//
// These test against the real Keychain using a unique prefix to avoid
// collisions with production data or other tests running in parallel.
// Each test cleans up its key after execution.

@Suite("KeychainHelper")
struct KeychainHelperTests {

    /// Unique prefix prevents collision with production keys or parallel test runs.
    private static let prefix = "test_kh_\(ProcessInfo.processInfo.globallyUniqueString.prefix(8))_"

    private func key(_ name: String) -> String { Self.prefix + name }

    /// Remove a test key from Keychain after use.
    private func cleanup(_ key: String) {
        // kSecAttrService MUST match the service scope used by KeychainHelper
        // ("com.quizzerai.store"). Without it, SecItemDelete silently fails to
        // match service-scoped items and the key leaks between test runs.
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: "com.quizzerai.store",
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - getInt / setInt round-trip

    @Test("setInt then getInt returns same value")
    func roundTrip() {
        let k = key("roundTrip")
        defer { cleanup(k) }

        KeychainHelper.setInt(42, forKey: k)
        let result = KeychainHelper.getInt(forKey: k)
        #expect(result == 42)
    }

    @Test("getInt returns nil for non-existent key")
    func missingKeyReturnsNil() {
        let result = KeychainHelper.getInt(forKey: key("nonExistent_\(UUID())"))
        #expect(result == nil)
    }

    @Test("setInt overwrites previous value")
    func overwrite() {
        let k = key("overwrite")
        defer { cleanup(k) }

        KeychainHelper.setInt(10, forKey: k)
        KeychainHelper.setInt(99, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == 99)
    }

    @Test("setInt stores zero correctly")
    func storesZero() {
        let k = key("zero")
        defer { cleanup(k) }

        KeychainHelper.setInt(0, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == 0)
    }

    @Test("setInt stores negative values via Int32 clamping")
    func storesNegative() {
        let k = key("negative")
        defer { cleanup(k) }

        KeychainHelper.setInt(-5, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == -5)
    }

    @Test("Large values are clamped to Int32 range")
    func largeValueClamped() {
        let k = key("clamp")
        defer { cleanup(k) }

        // Int.max exceeds Int32.max — should clamp to Int32.max (2_147_483_647)
        KeychainHelper.setInt(Int(Int32.max) + 100, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == Int(Int32.max))
    }

    // MARK: - Boundary values for free-card counter

    @Test("Stores values 0 through 20 (free-card range)", arguments: [0, 1, 10, 19, 20])
    func freeCardRangeValues(value: Int) {
        let k = key("freeRange_\(value)")
        defer { cleanup(k) }

        KeychainHelper.setInt(value, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == value)
    }

    // MARK: - getBool / setBool (T-6)

    @Test("setBool true round-trips to getBool true")
    func boolTrueRoundTrip() {
        let k = key("bool_true")
        defer { cleanup(k) }
        KeychainHelper.setBool(true, forKey: k)
        #expect(KeychainHelper.getBool(forKey: k) == true)
    }

    @Test("setBool false round-trips to getBool false")
    func boolFalseRoundTrip() {
        let k = key("bool_false")
        defer { cleanup(k) }
        KeychainHelper.setBool(false, forKey: k)
        #expect(KeychainHelper.getBool(forKey: k) == false)
    }

    @Test("getBool returns nil for missing key")
    func boolMissingKeyReturnsNil() {
        let result = KeychainHelper.getBool(forKey: key("bool_missing_\(UUID())"))
        #expect(result == nil)
    }

    @Test("setBool overwrites existing value (false → true)")
    func boolOverwriteFalseToTrue() {
        let k = key("bool_overwrite")
        defer { cleanup(k) }
        KeychainHelper.setBool(false, forKey: k)
        KeychainHelper.setBool(true, forKey: k)
        #expect(KeychainHelper.getBool(forKey: k) == true)
    }

    @Test("setBool overwrites existing value (true → false)")
    func boolOverwriteTrueToFalse() {
        let k = key("bool_overwrite_tf")
        defer { cleanup(k) }
        KeychainHelper.setBool(true, forKey: k)
        KeychainHelper.setBool(false, forKey: k)
        #expect(KeychainHelper.getBool(forKey: k) == false)
    }

    // MARK: - getDouble / setDouble (T-6)

    @Test("setDouble round-trips a positive timestamp")
    func doublePositiveTimestamp() {
        let k = key("double_ts")
        defer { cleanup(k) }
        let ts = Date().timeIntervalSince1970
        KeychainHelper.setDouble(ts, forKey: k)
        let result = KeychainHelper.getDouble(forKey: k)
        #expect(result != nil)
        #expect(abs(result! - ts) < 0.000001)
    }

    @Test("setDouble round-trips zero")
    func doubleZero() {
        let k = key("double_zero")
        defer { cleanup(k) }
        KeychainHelper.setDouble(0.0, forKey: k)
        #expect(KeychainHelper.getDouble(forKey: k) == 0.0)
    }

    @Test("setDouble round-trips a negative value")
    func doubleNegative() {
        let k = key("double_neg")
        defer { cleanup(k) }
        KeychainHelper.setDouble(-12345.678, forKey: k)
        let result = KeychainHelper.getDouble(forKey: k)
        #expect(result != nil)
        #expect(abs(result! - (-12345.678)) < 0.000001)
    }

    @Test("getDouble returns nil for missing key")
    func doubleMissingKeyReturnsNil() {
        let result = KeychainHelper.getDouble(forKey: key("double_missing_\(UUID())"))
        #expect(result == nil)
    }

    @Test("setDouble overwrites previous value")
    func doubleOverwrite() {
        let k = key("double_overwrite")
        defer { cleanup(k) }
        KeychainHelper.setDouble(1.0, forKey: k)
        KeychainHelper.setDouble(9.9, forKey: k)
        let result = KeychainHelper.getDouble(forKey: k)
        #expect(result != nil)
        #expect(abs(result! - 9.9) < 0.000001)
    }

    // MARK: - getString / setString (T-6)

    @Test("setString round-trips an ASCII string")
    func stringASCIIRoundTrip() {
        let k = key("str_ascii")
        defer { cleanup(k) }
        KeychainHelper.setString("hello_world", forKey: k)
        #expect(KeychainHelper.getString(forKey: k) == "hello_world")
    }

    @Test("setString round-trips a Unicode string (emoji)")
    func stringUnicodeRoundTrip() {
        let k = key("str_unicode")
        defer { cleanup(k) }
        KeychainHelper.setString("Привет 🎉", forKey: k)
        #expect(KeychainHelper.getString(forKey: k) == "Привет 🎉")
    }

    @Test("setString round-trips an empty string")
    func stringEmptyRoundTrip() {
        let k = key("str_empty")
        defer { cleanup(k) }
        KeychainHelper.setString("", forKey: k)
        #expect(KeychainHelper.getString(forKey: k) == "")
    }

    @Test("getString returns nil for missing key")
    func stringMissingKeyReturnsNil() {
        let result = KeychainHelper.getString(forKey: key("str_missing_\(UUID())"))
        #expect(result == nil)
    }

    @Test("setString overwrites previous value")
    func stringOverwrite() {
        let k = key("str_overwrite")
        defer { cleanup(k) }
        KeychainHelper.setString("first", forKey: k)
        KeychainHelper.setString("second", forKey: k)
        #expect(KeychainHelper.getString(forKey: k) == "second")
    }

    // MARK: - remove (T-6)

    @Test("remove deletes an existing Int key — getInt returns nil afterwards")
    func removeExistingIntKey() {
        let k = key("remove_int")
        KeychainHelper.setInt(7, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == 7)
        KeychainHelper.remove(forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == nil)
    }

    @Test("remove deletes an existing Bool key — getBool returns nil afterwards")
    func removeExistingBoolKey() {
        let k = key("remove_bool")
        KeychainHelper.setBool(true, forKey: k)
        KeychainHelper.remove(forKey: k)
        #expect(KeychainHelper.getBool(forKey: k) == nil)
    }

    @Test("remove deletes an existing String key — getString returns nil afterwards")
    func removeExistingStringKey() {
        let k = key("remove_string")
        KeychainHelper.setString("bye", forKey: k)
        KeychainHelper.remove(forKey: k)
        #expect(KeychainHelper.getString(forKey: k) == nil)
    }

    @Test("remove on a non-existent key is a no-op (does not crash)")
    func removeNonExistentKeyIsNoop() {
        // Must not throw or crash
        KeychainHelper.remove(forKey: key("remove_missing_\(UUID())"))
    }

    @Test("remove followed by set re-creates the key correctly")
    func removeAndResetKey() {
        let k = key("remove_reset")
        defer { cleanup(k) }
        KeychainHelper.setInt(5, forKey: k)
        KeychainHelper.remove(forKey: k)
        KeychainHelper.setInt(42, forKey: k)
        #expect(KeychainHelper.getInt(forKey: k) == 42)
    }
}

// MARK: - Import Security for cleanup

import Security
