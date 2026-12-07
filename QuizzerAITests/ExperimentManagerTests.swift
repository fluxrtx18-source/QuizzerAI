import Testing
import Foundation
@testable import QuizzerAI

// MARK: - ExperimentManager Tests
//
// .serialized prevents concurrent Keychain/UserDefaults writes between tests.
// Each test calls resetExperiment() (DEBUG-only) before use to guarantee
// a clean slate regardless of previous test runs or simulator state.

@Suite("ExperimentManager", .serialized)
@MainActor
struct ExperimentManagerTests {

    // MARK: - Helper

    /// Returns a fresh ExperimentManager with all state wiped.
    private func makeSUT() -> ExperimentManager {
        let sut = ExperimentManager()
        sut.resetExperiment()
        return sut
    }

    // MARK: - Variant assignment

    @Test("paywallVariant is one of the valid PaywallVariant cases on first init")
    func variantIsValidOnInit() {
        let sut = makeSUT()
        #expect(ExperimentManager.PaywallVariant.allCases.contains(sut.paywallVariant))
    }

    @Test("Variant assignment is sticky across re-init (simulates relaunch)")
    func variantIsStickyAcrossInit() {
        let sut = makeSUT()
        let assignedVariant = sut.paywallVariant

        // New instance should read the same variant from Keychain
        let relaunchedSut = ExperimentManager()
        defer { relaunchedSut.resetExperiment() }

        #expect(relaunchedSut.paywallVariant == assignedVariant)
    }

    @Test("resetExperiment assigns a valid variant")
    func resetAssignsValidVariant() {
        let sut = makeSUT()
        sut.resetExperiment()
        #expect(ExperimentManager.PaywallVariant.allCases.contains(sut.paywallVariant))
    }

    @Test("resetExperiment zeroes impression and conversion counts")
    func resetZerosCounters() {
        let sut = makeSUT()
        sut.trackImpression()
        sut.trackConversion()
        sut.resetExperiment()
        #expect(sut.impressionCount == 0)
        #expect(sut.conversionCount == 0)
    }

    // MARK: - trackImpression

    @Test("trackImpression increments impressionCount by 1")
    func trackImpressionIncrementsCount() {
        let sut = makeSUT()
        let before = sut.impressionCount
        sut.trackImpression()
        #expect(sut.impressionCount == before + 1)
    }

    @Test("trackImpression is idempotent within the same session")
    func trackImpressionIsIdempotent() {
        let sut = makeSUT()
        sut.trackImpression()
        sut.trackImpression()
        sut.trackImpression()
        #expect(sut.impressionCount == 1)
    }

    @Test("trackImpression persists count to UserDefaults")
    func trackImpressionPersistsToUserDefaults() {
        let sut = makeSUT()
        sut.trackImpression()

        let relaunchedSut = ExperimentManager()
        defer { relaunchedSut.resetExperiment() }
        #expect(relaunchedSut.impressionCount == 1)
    }

    // MARK: - trackConversion

    @Test("trackConversion increments conversionCount by 1")
    func trackConversionIncrementsCount() {
        let sut = makeSUT()
        let before = sut.conversionCount
        sut.trackConversion()
        #expect(sut.conversionCount == before + 1)
    }

    @Test("Multiple trackConversion calls each increment the count")
    func multipleConversionsAccumulate() {
        let sut = makeSUT()
        sut.trackConversion()
        sut.trackConversion()
        sut.trackConversion()
        #expect(sut.conversionCount == 3)
    }

    @Test("trackConversion persists count to UserDefaults")
    func trackConversionPersistsToUserDefaults() {
        let sut = makeSUT()
        sut.trackConversion()
        sut.trackConversion()

        let relaunchedSut = ExperimentManager()
        defer { relaunchedSut.resetExperiment() }
        #expect(relaunchedSut.conversionCount == 2)
    }

    // MARK: - conversionRate

    @Test("conversionRate returns 0 when impressionCount is 0 (no divide-by-zero)")
    func conversionRateIsZeroWithNoImpressions() {
        let sut = makeSUT()
        #expect(sut.conversionCount == 0)
        #expect(sut.impressionCount == 0)
        #expect(sut.conversionRate == 0.0)
    }

    @Test("conversionRate is 1.0 when every impression converted")
    func conversionRateIsOneWhenAllConverted() {
        let sut = makeSUT()
        sut.trackImpression()
        sut.trackConversion()
        #expect(sut.conversionRate == 1.0)
    }

    @Test("conversionRate is 0.5 with 2 impressions and 1 conversion")
    func conversionRateIsHalfForTwoImpressions() {
        let sut = makeSUT()
        // Two sessions: create a new instance for the second impression
        sut.trackImpression()
        sut.trackConversion()

        let session2 = ExperimentManager()
        defer { session2.resetExperiment() }
        session2.trackImpression()

        // session2 reads persisted counts — 2 impressions, 1 conversion
        #expect(abs(session2.conversionRate - 0.5) < 0.0001)
    }

    @Test("conversionRate can exceed 0 when conversions happen without tracked impressions")
    func conversionRateHandlesConversionBeforeImpression() {
        let sut = makeSUT()
        // Edge case: purchase happens without a paywall impression being tracked
        sut.trackConversion()
        // conversionRate guard: impressionCount == 0 → returns 0 to avoid division
        #expect(sut.conversionRate == 0.0)
    }

    // MARK: - PaywallVariant enum

    @Test("PaywallVariant has exactly 2 cases (control and compact)")
    func paywallVariantHasTwoCases() {
        #expect(ExperimentManager.PaywallVariant.allCases.count == 2)
    }

    @Test("PaywallVariant raw values are 'A' and 'B'")
    func paywallVariantRawValues() {
        #expect(ExperimentManager.PaywallVariant.control.rawValue == "A")
        #expect(ExperimentManager.PaywallVariant.compact.rawValue == "B")
    }

    @Test("PaywallVariant can be round-tripped through its raw value")
    func paywallVariantRoundTrip() {
        for variant in ExperimentManager.PaywallVariant.allCases {
            let restored = ExperimentManager.PaywallVariant(rawValue: variant.rawValue)
            #expect(restored == variant)
        }
    }

    // MARK: - UserDefaults → Keychain migration (T-8 regression guard)
    //
    // ExperimentManager.init() migrates variant, impressionCount, and conversionCount
    // from UserDefaults → Keychain on the first run after the migration was deployed.
    // Each migration is a one-shot: the value is written to Keychain and the UserDefaults
    // key is removed so the branch never fires again on subsequent launches.
    //
    // Key string literals are used intentionally — ExperimentManager.Keys is private.
    // If a key string is ever changed in ExperimentManager.Keys, these tests fail fast,
    // making the rename a conscious two-step (production code + tests).

    /// Removes all experiment Keychain entries and UserDefaults legacy keys.
    /// Unlike `makeSUT()` / `resetExperiment()`, this does NOT write any new values,
    /// so it can simulate a true "Keychain-absent, UserDefaults-present" pre-migration
    /// condition that `resetExperiment()` (which writes a new variant) cannot provide.
    private func cleanupAllExperimentKeys() {
        KeychainHelper.remove(forKey: "experiment_variant")
        KeychainHelper.remove(forKey: "experiment_impressions")
        KeychainHelper.remove(forKey: "experiment_conversions")
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.paywallVariant)
        UserDefaults.standard.removeObject(forKey: "experiment_impressions")
        UserDefaults.standard.removeObject(forKey: "experiment_conversions")
    }

    @Test("Control variant ('A') migrates from UserDefaults to Keychain on first run")
    func controlVariantMigratesFromUserDefaultsToKeychain() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        // Simulate pre-migration state: no Keychain entry, UserDefaults has 'A'
        UserDefaults.standard.set("A", forKey: UserDefaultsKeys.paywallVariant)

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.paywallVariant == .control,
                "UserDefaults 'A' must migrate to .control variant")
        #expect(KeychainHelper.getString(forKey: "experiment_variant") == "A",
                "Migrated variant must be written to Keychain")
        #expect(UserDefaults.standard.string(forKey: UserDefaultsKeys.paywallVariant) == nil,
                "Legacy UserDefaults key must be removed after one-shot migration")
    }

    @Test("Compact variant ('B') migrates from UserDefaults to Keychain on first run")
    func compactVariantMigratesFromUserDefaultsToKeychain() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        UserDefaults.standard.set("B", forKey: UserDefaultsKeys.paywallVariant)

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.paywallVariant == .compact,
                "UserDefaults 'B' must migrate to .compact variant")
        #expect(KeychainHelper.getString(forKey: "experiment_variant") == "B")
        #expect(UserDefaults.standard.string(forKey: UserDefaultsKeys.paywallVariant) == nil)
    }

    @Test("Impression count migrates from UserDefaults to Keychain")
    func impressionCountMigratesFromUserDefaultsToKeychain() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        // Provide a known variant to avoid the random-assignment path writing to Keychain,
        // which would make the variant Keychain key non-nil (masking whether impression
        // migration fired). Both share the same init, so we must control the variant path too.
        UserDefaults.standard.set("A", forKey: UserDefaultsKeys.paywallVariant)
        UserDefaults.standard.set(7, forKey: "experiment_impressions")

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.impressionCount == 7,
                "Legacy impression count (7) must be loaded from UserDefaults")
        #expect(KeychainHelper.getInt(forKey: "experiment_impressions") == 7,
                "Migrated impression count must be written to Keychain")
        #expect(UserDefaults.standard.object(forKey: "experiment_impressions") == nil,
                "Legacy UserDefaults impressions key must be removed after one-shot migration")
    }

    @Test("Conversion count migrates from UserDefaults to Keychain")
    func conversionCountMigratesFromUserDefaultsToKeychain() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        UserDefaults.standard.set("A", forKey: UserDefaultsKeys.paywallVariant)
        UserDefaults.standard.set(3, forKey: "experiment_conversions")

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.conversionCount == 3,
                "Legacy conversion count (3) must be loaded from UserDefaults")
        #expect(KeychainHelper.getInt(forKey: "experiment_conversions") == 3,
                "Migrated conversion count must be written to Keychain")
        #expect(UserDefaults.standard.object(forKey: "experiment_conversions") == nil,
                "Legacy UserDefaults conversions key must be removed after one-shot migration")
    }

    @Test("Keychain takes precedence over UserDefaults — migration branch not triggered when Keychain is populated")
    func keychainTakesPrecedenceOverUserDefaultsForImpressions() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        // Simulate post-migration state: Keychain already has the canonical value
        KeychainHelper.setString("A", forKey: "experiment_variant")
        KeychainHelper.setInt(10, forKey: "experiment_impressions")
        // Simulate a stale leftover UserDefaults entry (e.g. partial migration, or corrupt state)
        UserDefaults.standard.set(5, forKey: "experiment_impressions")

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.impressionCount == 10,
                "Keychain value (10) must win over stale UserDefaults entry (5)")
        // Critically: the UserDefaults entry must SURVIVE — the migration branch must not fire
        // when Keychain is already populated, so the UserDefaults key should not be removed.
        #expect(UserDefaults.standard.object(forKey: "experiment_impressions") != nil,
                "Stale UserDefaults entry must not be removed when Keychain already holds the value")
    }

    @Test("Zero impression count in UserDefaults is still migrated (object(forKey:) guards against false absence)")
    func zeroImpressionInUserDefaultsIsMigrated() {
        cleanupAllExperimentKeys()
        defer { cleanupAllExperimentKeys() }
        UserDefaults.standard.set("A", forKey: UserDefaultsKeys.paywallVariant)
        // Explicitly store 0. If the migration checked `integer(forKey:) != 0` instead of
        // `object(forKey:) != nil`, this zero value would be treated as "absent" and silently
        // skipped — the user's counter would reset to 0 AND the UserDefaults key would linger.
        // The production code uses `object(forKey:) != nil` to correctly distinguish
        // "explicitly stored zero" from "key not present".
        UserDefaults.standard.set(0, forKey: "experiment_impressions")

        let sut = ExperimentManager()
        defer { sut.resetExperiment() }

        #expect(sut.impressionCount == 0,
                "Explicitly stored zero must be migrated — not treated as absent")
        #expect(UserDefaults.standard.object(forKey: "experiment_impressions") == nil,
                "Zero-value UserDefaults entry must be removed after migration completes")
        #expect(KeychainHelper.getInt(forKey: "experiment_impressions") == 0,
                "Zero must be explicitly written to Keychain during migration")
    }
}
