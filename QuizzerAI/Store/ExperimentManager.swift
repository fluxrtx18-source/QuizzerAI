import Foundation
import Observation
import os

// MARK: - Paywall Experiment

/// Lightweight, native A/B testing for paywall variants.
///
/// Assigns each user to a variant on first access and persists the assignment
/// in UserDefaults so the user always sees the same paywall. Tracks conversion
/// events (impression → purchase) for later analysis.
///
/// ## How It Works
/// 1. On first paywall impression, user is randomly assigned to a variant
/// 2. Assignment is sticky (persisted in UserDefaults)
/// 3. Each impression and conversion is logged with timestamp
/// 4. Analytics can be exported via `experimentReport()`
@Observable
@MainActor
final class ExperimentManager {

    // MARK: - Variants

    /// Paywall layout variants for A/B testing.
    enum PaywallVariant: String, CaseIterable, Codable {
        /// Control: current paywall (timeline + plan cards + lifetime divider)
        case control = "A"
        /// Treatment: compact urgency-driven paywall (social proof + countdown + single CTA)
        case compact = "B"
    }

    // MARK: - State

    /// The assigned paywall variant for this user. Sticky once set.
    private(set) var paywallVariant: PaywallVariant

    /// Number of times the paywall has been shown in this variant.
    private(set) var impressionCount: Int

    /// Number of successful purchases made from the paywall.
    private(set) var conversionCount: Int

    /// Guards against double-counting a single paywall presentation.
    /// Resets on each app launch — one impression per session is correct behaviour.
    /// Stored here (not in the View as @State) so it survives sheet dismiss/re-present
    /// within the same session without inflating the impression counter.
    ///
    /// `@ObservationIgnored`: this flag is never read by any SwiftUI view body, so it
    /// must not participate in the observation graph. Without this annotation, toggling
    /// it from `trackImpression()` would invalidate every view that accessed any other
    /// ExperimentManager property in the same body evaluation.
    @ObservationIgnored private var sessionImpressionTracked = false

    // MARK: - Social Proof (Variant B)

    /// User-count string shown in PaywallVariantB's social proof pills.
    /// Centralised here so it can be updated in one place without touching the view.
    let socialProofStudents = "10,000+ students"

    /// Rating string shown in PaywallVariantB's social proof pills.
    let socialProofRating = "4.8★ rating"

    // MARK: - Keys

    private enum Keys {
        // Variant stored in Keychain — survives reinstall so A/B assignment is stable
        static let variantKeychain  = "experiment_variant"
        // Legacy UserDefaults key — migrated on first run, then removed
        static let variantLegacy    = UserDefaultsKeys.paywallVariant
        // Counters now stored in Keychain — same string as the old UserDefaults key,
        // different storage backend. Migration reads from UserDefaults on first run,
        // copies to Keychain, then removes the UserDefaults entry so it's a one-shot.
        // Keychain survives reinstall: prevents impression/conversion counts resetting
        // on reinstall, which would artificially inflate future conversion rates.
        static let impressions      = "experiment_impressions"
        static let conversions      = "experiment_conversions"
        static let assignedDate     = "experiment_assigned_date"
    }

    // MARK: - Init

    // Explicit @MainActor satisfies Swift 6 strict-concurrency static verification.
    // The class is already @MainActor, so the implicit rule applies — but the annotation
    // makes the compiler prove it at compile time rather than relying on the implicit
    // "all @MainActor class members are main-actor-isolated" inference, which is only
    // a runtime guarantee in older Swift versions.
    @MainActor
    init() {
        let defaults = UserDefaults.standard

        // Load or assign variant — prefer Keychain, migrate UserDefaults on first run.
        // Keychain survives reinstall, keeping each user in a consistent variant bucket
        // for the lifetime of the experiment (not just the app install).
        if let raw = KeychainHelper.getString(forKey: Keys.variantKeychain),
           let saved = PaywallVariant(rawValue: raw) {
            self.paywallVariant = saved
        } else if let raw = defaults.string(forKey: Keys.variantLegacy),
                  let saved = PaywallVariant(rawValue: raw) {
            // One-time migration from UserDefaults → Keychain
            KeychainHelper.setString(raw, forKey: Keys.variantKeychain)
            defaults.removeObject(forKey: Keys.variantLegacy)
            self.paywallVariant = saved
        } else {
            // First launch — assign a random 50/50 variant and persist to Keychain.
            // assignedDate goes to Keychain (not UserDefaults) so experiment duration
            // calculations survive reinstall; UserDefaults is cleared on reinstall but
            // Keychain is not, keeping `assigned_date` coherent with the stable variant.
            let variant: PaywallVariant = Bool.random() ? .control : .compact
            KeychainHelper.setString(variant.rawValue, forKey: Keys.variantKeychain)
            KeychainHelper.setDouble(Date.now.timeIntervalSince1970, forKey: Keys.assignedDate)
            self.paywallVariant = variant
            AppLog.store.info("Experiment: assigned variant \(variant.rawValue, privacy: .public)")
        }

        // Load counters — prefer Keychain, migrate UserDefaults on first run.
        // `integer(forKey:)` returns 0 for missing keys, so distinguish "missing"
        // from "zero" by checking `object(forKey:)` before reading the integer.
        if let saved = KeychainHelper.getInt(forKey: Keys.impressions) {
            self.impressionCount = saved
        } else if defaults.object(forKey: Keys.impressions) != nil {
            let legacy = defaults.integer(forKey: Keys.impressions)
            KeychainHelper.setInt(legacy, forKey: Keys.impressions)
            defaults.removeObject(forKey: Keys.impressions)
            self.impressionCount = legacy
        } else {
            self.impressionCount = 0
        }

        if let saved = KeychainHelper.getInt(forKey: Keys.conversions) {
            self.conversionCount = saved
        } else if defaults.object(forKey: Keys.conversions) != nil {
            let legacy = defaults.integer(forKey: Keys.conversions)
            KeychainHelper.setInt(legacy, forKey: Keys.conversions)
            defaults.removeObject(forKey: Keys.conversions)
            self.conversionCount = legacy
        } else {
            self.conversionCount = 0
        }
    }

    // MARK: - Tracking

    /// Call when the paywall is displayed to the user.
    ///
    /// Idempotent within a session: only the first call per app launch increments
    /// the counter. Sheet dismiss/re-present (e.g. swipe-to-dismiss then reopen)
    /// does NOT inflate the impression count because `sessionImpressionTracked`
    /// is reset only at app launch, not at view lifecycle.
    func trackImpression() {
        guard !sessionImpressionTracked else { return }
        sessionImpressionTracked = true
        impressionCount += 1
        KeychainHelper.setInt(impressionCount, forKey: Keys.impressions)
        AppLog.store.info("Experiment: impression #\(self.impressionCount) for variant \(self.paywallVariant.rawValue, privacy: .public)")
    }

    /// Call when a successful purchase is made from the paywall.
    func trackConversion() {
        conversionCount += 1
        KeychainHelper.setInt(conversionCount, forKey: Keys.conversions)
        AppLog.store.info("Experiment: conversion #\(self.conversionCount) for variant \(self.paywallVariant.rawValue, privacy: .public)")
    }

    /// Conversion rate for the current variant (0.0–1.0).
    var conversionRate: Double {
        guard impressionCount > 0 else { return 0 }
        return Double(conversionCount) / Double(impressionCount)
    }

    // MARK: - Debug Utilities

#if DEBUG
    /// Returns a summary dict suitable for logging or analytics export.
    /// Only available in debug builds — not part of the production API surface.
    func experimentReport() -> [String: Any] {
        // assignedDate is now stored in Keychain (survives reinstall).
        // Fall back to UserDefaults for legacy data written before this migration.
        let assignedDate = KeychainHelper.getDouble(forKey: Keys.assignedDate)
            ?? UserDefaults.standard.double(forKey: Keys.assignedDate)
        return [
            "variant": paywallVariant.rawValue,
            "impressions": impressionCount,
            "conversions": conversionCount,
            "conversion_rate": conversionRate,
            "assigned_date": assignedDate
        ]
    }

    /// Clears assignment and counters. Only call from debug/test code.
    func resetExperiment() {
        let defaults = UserDefaults.standard
        KeychainHelper.remove(forKey: Keys.variantKeychain)
        KeychainHelper.remove(forKey: Keys.impressions)
        KeychainHelper.remove(forKey: Keys.conversions)
        KeychainHelper.remove(forKey: Keys.assignedDate)
        // Also remove any residual UserDefaults entries from before the migration
        defaults.removeObject(forKey: Keys.impressions)
        defaults.removeObject(forKey: Keys.conversions)
        defaults.removeObject(forKey: Keys.assignedDate)

        let variant: PaywallVariant = Bool.random() ? .control : .compact
        KeychainHelper.setString(variant.rawValue, forKey: Keys.variantKeychain)
        KeychainHelper.setDouble(Date.now.timeIntervalSince1970, forKey: Keys.assignedDate)
        paywallVariant = variant
        impressionCount = 0
        conversionCount = 0
        sessionImpressionTracked = false
    }
#endif
}
