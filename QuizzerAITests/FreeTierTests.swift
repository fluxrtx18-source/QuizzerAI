import Testing
import Foundation
import Security
@testable import QuizzerAI

// MARK: - Free-Tier Boundary Tests
//
// Tests the free-card gating logic in StoreManager:
// - canCreateCard boundary at 0, 19, 20
// - canCreateCard third branch: bonusScansRemaining > 0 allows card creation
// - consumeFreeCard increments and caps at limit
// - consumeFreeCard drains bonusScans when free tier is exhausted
// - freeCardsRemaining is computed correctly
// - Keychain persistence and UserDefaults migration
//
// ISOLATION: Swift Testing creates a fresh struct instance per test, so `init()`
// runs before every test. We reset both Keychain and UserDefaults keys there to
// guarantee clean state regardless of prior test runs, simulator state, or failures
// mid-test that prevented teardown.
//
// NOTE: StoreManager starts StoreKit listeners on init — they fail
// silently in a test environment, which is intentional and harmless here.

@Suite("Free Tier", .serialized)
@MainActor
struct FreeTierTests {

    // MARK: - Per-test isolation

    private static let keychainService = "com.quizzerai.store"

    /// Runs before every test (Swift Testing re-creates the struct per test).
    /// Resets all keys that StoreManager reads on init to a known-zero state.
    init() {
        resetKeychain(key: UserDefaultsKeys.freeCardsUsed)
        resetKeychain(key: UserDefaultsKeys.bonusScansRemaining)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.freeCardsUsed)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.bonusScansRemaining)
    }

    /// Removes a Keychain item using the correct service scope that
    /// KeychainHelper uses. A missing `kSecAttrService` in the query
    /// silently fails to match production-scoped items on real devices.
    private func resetKeychain(key: String) {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Fresh state

    @Test("Fresh StoreManager starts with canCreateCard == true")
    func freshStoreCanCreate() {
        let store = StoreManager()
        #expect(store.canCreateCard == true)
        #expect(store.freeCardsRemaining == StoreManager.freeCardLimit)
        #expect(store.freeCardsUsed == 0)
    }

    // MARK: - consumeFreeCard: free tier branch

    @Test("consumeFreeCard increments freeCardsUsed by 1")
    func consumeIncrements() {
        let store = StoreManager()
        let before = store.freeCardsUsed
        store.consumeFreeCard()
        #expect(store.freeCardsUsed == before + 1)
    }

    @Test("consumeFreeCard caps at freeCardLimit (no overflow past 5)")
    func consumeCapsAtLimit() {
        KeychainHelper.setInt(StoreManager.freeCardLimit, forKey: UserDefaultsKeys.freeCardsUsed)
        let store = StoreManager()
        store.consumeFreeCard()
        #expect(store.freeCardsUsed == StoreManager.freeCardLimit)
    }

    // MARK: - Boundary: last free card

    @Test("canCreateCard is true with 4 scans used (1 remaining)")
    func lastFreeCard() {
        KeychainHelper.setInt(4, forKey: UserDefaultsKeys.freeCardsUsed)
        let store = StoreManager()
        #expect(store.canCreateCard == true)
        #expect(store.freeCardsRemaining == 1)
    }

    // MARK: - Boundary: exhausted free tier

    @Test("canCreateCard is false with 5 scans used and 0 bonus scans")
    func exhaustedFreeCardsNoBonus() {
        KeychainHelper.setInt(5, forKey: UserDefaultsKeys.freeCardsUsed)
        let store = StoreManager()
        #expect(store.canCreateCard == false)
        #expect(store.freeCardsRemaining == 0)
    }

    // MARK: - Third branch: bonusScansRemaining > 0

    @Test("canCreateCard is true when free tier exhausted but bonusScansRemaining > 0")
    func canCreateCardWithBonusScans() {
        KeychainHelper.setInt(5, forKey: UserDefaultsKeys.freeCardsUsed)
        KeychainHelper.setInt(5, forKey: UserDefaultsKeys.bonusScansRemaining)
        let store = StoreManager()
        #expect(store.freeCardsUsed == 5)
        #expect(store.freeCardsRemaining == 0)
        #expect(store.bonusScansRemaining == 5)
        #expect(store.canCreateCard == true)
    }

    @Test("consumeFreeCard drains bonusScansRemaining when free tier is exhausted")
    func consumeDrainsBonusScans() {
        KeychainHelper.setInt(5, forKey: UserDefaultsKeys.freeCardsUsed)
        KeychainHelper.setInt(3, forKey: UserDefaultsKeys.bonusScansRemaining)
        let store = StoreManager()
        store.consumeFreeCard()
        #expect(store.bonusScansRemaining == 2)
        #expect(store.freeCardsUsed == 5, "freeCardsUsed must not increase past the limit")
    }

    @Test("canCreateCard becomes false after last bonus scan is consumed")
    func canCreateCardFalseAfterLastBonusScan() {
        KeychainHelper.setInt(5, forKey: UserDefaultsKeys.freeCardsUsed)
        KeychainHelper.setInt(1, forKey: UserDefaultsKeys.bonusScansRemaining)
        let store = StoreManager()
        #expect(store.canCreateCard == true)
        store.consumeFreeCard()
        #expect(store.bonusScansRemaining == 0)
        #expect(store.canCreateCard == false)
    }

    // MARK: - freeCardsRemaining computed property

    @Test("freeCardsRemaining matches limit minus used", arguments: [0, 1, 3, 4, 5])
    func remainingMatchesFormula(used: Int) {
        KeychainHelper.setInt(used, forKey: UserDefaultsKeys.freeCardsUsed)
        let store = StoreManager()
        let expected = max(0, StoreManager.freeCardLimit - used)
        #expect(store.freeCardsRemaining == expected)
    }

    // MARK: - Keychain persistence

    @Test("consumeFreeCard persists updated count to Keychain")
    func consumePersistsToKeychain() {
        let store = StoreManager()
        store.consumeFreeCard()
        store.consumeFreeCard()
        store.consumeFreeCard()
        let persisted = KeychainHelper.getInt(forKey: UserDefaultsKeys.freeCardsUsed)
        #expect(persisted == 3)
    }

    // MARK: - UserDefaults → Keychain migration

    @Test("Init migrates legacy UserDefaults freeCardsUsed value to Keychain")
    func migratesFromUserDefaults() {
        // Simulate legacy state: value only in UserDefaults (no Keychain entry)
        UserDefaults.standard.set(7, forKey: UserDefaultsKeys.freeCardsUsed)

        let store = StoreManager()
        #expect(store.freeCardsUsed == 7)

        // Verify migration happened — Keychain should now hold the value
        let keychainValue = KeychainHelper.getInt(forKey: UserDefaultsKeys.freeCardsUsed)
        #expect(keychainValue == 7)
    }

    // MARK: - Automatic Scan Refund on Failed OCR

    @Test("refundScanSlot restores free scan pool and never goes below zero")
    func refundRestoresFreePool() {
        let store = StoreManager()
        store.consumeFreeCard()
        #expect(store.freeCardsUsed == 1)

        store.refundScanSlot()
        #expect(store.freeCardsUsed == 0)
        #expect(store.freeCardsRemaining == StoreManager.freeScanLimit)

        // Calling refund again at 0 must not underflow
        store.refundScanSlot()
        #expect(store.freeCardsUsed == 0)
    }

    @Test("refundScanSlot restores bonus scan pool when bonus pool was debited")
    func refundRestoresBonusPool() {
        let store = StoreManager()
        for _ in 0 ..< StoreManager.freeScanLimit {
            store.consumeFreeCard()
        }
        store.creditBonusScans(3)
        store.consumeFreeCard()
        #expect(store.bonusScansRemaining == 2)

        store.refundScanSlot()
        #expect(store.bonusScansRemaining == 3)
        #expect(store.freeCardsUsed == StoreManager.freeScanLimit)
    }

    @Test("DeckCardFilter matches pending, hard, and mastered cards accurately")
    func deckCardFilterMatches() {
        let pendingCard = Flashcard()
        pendingCard.state = .pending

        let hardCard = Flashcard()
        hardCard.state = .active
        hardCard.difficulty = 5
        hardCard.reviewCount = 1

        let masteredCard = Flashcard()
        masteredCard.state = .active
        masteredCard.difficulty = 2
        masteredCard.reviewCount = 3

        #expect(DeckCardFilter.all.matches(pendingCard))
        #expect(DeckCardFilter.pending.matches(pendingCard))
        #expect(!DeckCardFilter.pending.matches(hardCard))

        #expect(DeckCardFilter.hard.matches(hardCard))
        #expect(!DeckCardFilter.hard.matches(masteredCard))

        #expect(DeckCardFilter.mastered.matches(masteredCard))
        #expect(!DeckCardFilter.mastered.matches(hardCard))
    }
}
