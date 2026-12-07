import Foundation

// MARK: - UserDefaults Keys

/// Typed namespace for UserDefaults (and Keychain-backed) persistence keys.
///
/// All keys used by `@AppStorage`, `UserDefaults.standard`, and `KeychainHelper`
/// across the app are declared here so that:
/// - A typo in one file cannot silently create a second independent key.
/// - New engineers can discover all persisted state without grepping the codebase.
/// - Tests can reference the same constants without copy-pasting raw strings.
///
/// Keys are grouped by subsystem. Add new keys here — not inline in the file that
/// first happens to need them.
enum UserDefaultsKeys {

    // MARK: Onboarding

    static let onboardingComplete = "onboardingComplete"
    /// Current onboarding step (raw Int of OnboardingStep). Persisted via @AppStorage
    /// so an OS low-memory termination during onboarding resumes at the correct step.
    static let onboardingStep     = "onboarding_current_step"
    /// User's selected study goal from the goal question step.
    static let onboardingGoal     = "onboarding_selected_goal"
    /// User's selected study level from the level question step.
    static let onboardingLevel    = "onboarding_selected_level"

    // MARK: Appearance

    static let appearanceMode     = "appearanceMode"
    /// Selected `AppTheme` raw value (Pure Glass / Solar Amber / Deep Ocean / Signal Lime).
    static let accentTheme        = "accentTheme"

    // MARK: Free tier / scan quota (Keychain-backed via KeychainHelper)

    /// Number of free flashcards the user has consumed. Max = StoreManager.freeCardLimit.
    static let freeCardsUsed       = "freeCardsUsed"
    /// Remaining bonus scans from consumable scan pack purchases.
    static let bonusScansRemaining = "bonusScansRemaining"

    // MARK: A/B experiment

    /// Experiment variant assignment for A/B paywall testing.
    static let paywallVariant      = "paywallVariant"

    // MARK: Win-back

    /// Unix timestamp when the user's subscription lapsed (for win-back detection).
    static let subscriptionLapsedDate = "subscriptionLapsedDate"
    /// Whether the user has already seen the win-back offer this lapse cycle.
    static let winBackOfferShown   = "winBackOfferShown"
}
