import Foundation
import os

/// Centralised diagnostic logging for QuizzerAI.
///
/// Uses Apple's `os.Logger` instead of `print()`. Logger messages are:
///   - Categorised by subsystem + category for easy filtering in Console.app
///   - Visible only when the log level is enabled (`.warning` for diagnostics)
///   - NOT written to stdout (unlike `print()`), so they don't trigger
///     Apple review flags for "excessive logging"
///
/// Usage:
///   `AppLog.ai.warning("OCR failed: \(error.localizedDescription, privacy: .public)")`
enum AppLog {
    // Dynamic lookup keeps the subsystem in sync if the bundle ID is ever changed in
    // Xcode without a matching code update. The fallback string prevents a crash if
    // this is somehow called before the bundle is fully initialised (unit test host).
    //
    // `nonisolated(unsafe)`: Bundle.main is @MainActor-isolated in iOS 26 / Swift 6.3,
    // which makes accessing it from a nonisolated static let initialiser a concurrency
    // violation. `nonisolated(unsafe)` opts out of the actor-isolation check here —
    // safe because (a) Bundle.main.bundleIdentifier is constant after launch, and
    // (b) static let is initialised exactly once under a global lock, so no data race.
    private nonisolated(unsafe) static let subsystem = Bundle.main.bundleIdentifier ?? "com.quizzerai"

    // MARK: - Privacy-label convention
    //
    // All Logger interpolations in this app follow these rules:
    //   • `privacy: .public`  — non-PII diagnostic values safe to appear in crash
    //                           reports and Console.app (e.g. OSStatus codes, enum
    //                           rawValues, card counts, file names).
    //   • `privacy: .private` — default; Apple redacts in production builds.
    //                           Use for anything that could identify a user or reveal
    //                           note content (question text, file paths, user IDs).
    // Never log raw card content, file payloads, or user-identifiable strings as .public.

    /// AI engine: OCR, Foundation Models, extraction pipeline
    static let ai         = Logger(subsystem: subsystem, category: "AI")
    /// StoreKit 2: products, entitlements, purchases
    static let store      = Logger(subsystem: subsystem, category: "Store")
    /// Camera session lifecycle: configuration, torch, start/stop
    static let camera     = Logger(subsystem: subsystem, category: "Camera")
    /// BGProcessingTask scheduling and execution
    static let background = Logger(subsystem: subsystem, category: "Background")
    /// SwiftUI view-level events: save failures, scan errors
    static let ui         = Logger(subsystem: subsystem, category: "UI")
    /// App lifecycle: container creation, background transitions
    static let app        = Logger(subsystem: subsystem, category: "App")
    /// Onboarding flow: step transitions, permission priming, demo interactions
    static let onboarding = Logger(subsystem: subsystem, category: "Onboarding")
}
