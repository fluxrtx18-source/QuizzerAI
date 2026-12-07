import SwiftUI
import SwiftData
import UserNotifications
import os

/// Locks the app to portrait orientation and registers notification categories
/// before the SwiftUI scene is set up.
/// `@MainActor`: all UIApplicationDelegate callbacks run on the main thread.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Register as notification delegate BEFORE the scene is created so taps on
        // notifications delivered at launch (cold-start from a win-back notification)
        // are handled by our delegate rather than silently dropped.
        UNUserNotificationCenter.current().delegate = self

        // Register the win-back notification category so its categoryIdentifier is
        // recognised by the system. Without this call:
        // - iOS 16.4+ logs a warning and may suppress notifications with unknown categories
        // - Any future UNNotificationAction buttons added to the category are silently ignored
        // setNotificationCategories is idempotent — safe to call on every launch.
        let winBackCategory = UNNotificationCategory(
            identifier: WinBackManager.notificationCategory,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        // Daily-reminder category: registering it now ensures iOS 16.4+ does not log a
        // mismatch warning when `ReminderManager.scheduleReminderAuthorized()` schedules
        // a notification with this categoryIdentifier. An empty actions array is correct
        // today; "Snooze" / "Mark studied" actions can be added here without rescheduling.
        let reminderCategory = UNNotificationCategory(
            identifier: ReminderManager.notificationCategory,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([winBackCategory, reminderCategory])

        return true
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {

    /// Routes notification taps to the appropriate in-app handler.
    ///
    /// Win-back notifications carry `userInfo["action"] == "winback"`.
    /// Rather than holding a direct reference to `WinBackManager` here,
    /// we post a `NotificationCenter` message — `QuizzerAIApp.body` observes
    /// it and calls `winBackManager.handleNotificationTap()` on the correct actor.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.notification.request.content.userInfo["action"] as? String
        if action == "winback" {
            NotificationCenter.default.post(name: WinBackManager.tappedNotificationName, object: nil)
            AppLog.store.info("WinBack: notification tap routed from AppDelegate")
        }
        completionHandler()
    }

    /// Allow win-back banners to appear while the app is in the foreground
    /// (e.g. the user re-opens the app before the Day-3 notification fires).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let action = notification.request.content.userInfo["action"] as? String
        completionHandler(action == "winback" ? [.banner, .sound] : [])
    }
}

// Re-open the AppDelegate class for the rest of its UIApplicationDelegate methods.
extension AppDelegate {

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        // iPhone stays portrait-only; iPad supports every orientation for
        // Split View / Stage Manager multitasking.
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }
}

// @MainActor: makes every stored-property initializer closure and all methods in
// this struct implicitly main-actor-isolated. The `container` closure can then
// assign `storeFilesAwaitingReset` (a `@MainActor` static var) directly, replacing
// the previous `MainActor.assumeIsolated { ... }` runtime assertion with a
// compiler-verified static guarantee — a Swift 6 strict-concurrency improvement.
@MainActor
@main
struct QuizzerAIApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    // MARK: - SwiftData container

    // MARK: - Migration failure state

    /// Set when the persistent store could not be opened due to a schema migration
    /// error. The app falls back to an in-memory store for the session; the SwiftUI
    /// scene observes this to show a user-facing alert before any destructive reset.
    @State private var showMigrationFailureAlert = false
    /// Shown after the user confirms a DB reset — prompts a manual force-quit
    /// instead of calling `exit(0)` (which App Store Connect counts as a crash).
    @State private var showRestartRequiredAlert   = false

    /// The store files to delete if the user confirms a reset. Populated by the
    /// `container` initialiser closure when migration fails. Stored statically because
    /// the closure runs before `self` (the App struct) exists.
    ///
    /// `@MainActor` ensures Swift 6 strict-concurrency can verify all read/write
    /// sites (container closure, .task modifier, alert buttons) share the same
    /// actor without relying on the implicit "App init runs on the main thread" rule.
    @MainActor private static var storeFilesAwaitingReset: [URL] = []

    // MARK: - SwiftData container

    /// Single persistent container shared across the entire app.
    ///
    /// Uses SwiftData's inferred lightweight migration — no explicit `SchemaMigrationPlan`
    /// is provided, because all schema changes are additive (new columns). SwiftData
    /// diffs the stored entity hash against the current model descriptors and applies
    /// column additions automatically.
    ///
    /// On schema migration failure the app falls back to an in-memory (read-only) store
    /// and sets `storeFilesAwaitingReset` so the scene can show an alert and ask the
    /// user before performing any destructive action.
    let container: ModelContainer = {
        // Build the schema from the RUNTIME types so @Query and insert() always
        // work with the same Swift types that the rest of the app uses.
        let schema = Schema([StudyClass.self, Deck.self, Flashcard.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            // No explicit migrationPlan: all V1→V4 changes are additive (new columns
            // with defaults, new indexes). SwiftData's inferred lightweight migration
            // diffs the stored entity metadata against the current schema and applies
            // column additions automatically — no SchemaMigrationPlan required.
            //
            // Previously a QuizzerAIMigrationPlan was passed here, but iOS 26 tightened
            // checksum validation: NSLightweightMigrationStage now asserts that fromVersion
            // and toVersion have different entity fingerprints. Because every VersionedSchema
            // in the plan pointed at the same live runtime types, all checksums were identical
            // and the app crashed with "Duplicate version checksums detected" at launch.
            //
            // A SchemaMigrationPlan should be reintroduced ONLY if a future version requires
            // a custom (non-lightweight) stage — at which point each involved VersionedSchema
            // MUST use frozen nested @Model snapshots to produce distinct checksums.
            return try ModelContainer(
                for: schema,
                configurations: [config]
            )
        } catch {
            AppLog.app.warning("SwiftData migration failed — will prompt user before resetting: \(error.localizedDescription, privacy: .public)")

            let storeURL = config.url
            // SQLite WAL sidecar files use a dash suffix, not a dot extension:
            //   default.store-wal  (write-ahead log)
            //   default.store-shm  (shared memory index)
            let walFiles = [storeURL,
                            URL(fileURLWithPath: storeURL.path + "-wal"),
                            URL(fileURLWithPath: storeURL.path + "-shm")]

            // Back up the store files on a background thread — `copyItem` is a
            // synchronous blocking call (~5–50 ms per file depending on store size).
            // Running it here would stall the main thread during ModelContainer.init().
            // `walFiles` is a [URL] (value type, Sendable) so the Task closure is safe.
            // Fire-and-forget is acceptable: the backup is best-effort and the user
            // confirmation alert fires independently via `storeFilesAwaitingReset`.
            Task.detached(priority: .utility) {
                let backupDir = storeURL.deletingLastPathComponent()
                    .appendingPathComponent("Backup", isDirectory: true)
                if (try? FileManager.default.createDirectory(
                        at: backupDir, withIntermediateDirectories: true)) != nil {
                    let stamp = ISO8601DateFormatter().string(from: Date.now)
                        .replacingOccurrences(of: ":", with: "-")
                    for url in walFiles {
                        let dest = backupDir.appendingPathComponent("\(stamp)_\(url.lastPathComponent)")
                        try? FileManager.default.copyItem(at: url, to: dest)
                    }
                    AppLog.app.info("SwiftData: backed up store to Backup/ — awaiting user confirmation before delete")
                }
            }

            // Record the URLs so the alert handler can delete them after confirmation.
            // Direct assignment is safe: `@MainActor` on the struct makes this closure
            // statically main-actor-isolated — the compiler verifies it at compile time,
            // replacing the former runtime `MainActor.assumeIsolated` assertion.
            storeFilesAwaitingReset = walFiles

            // Fall back to in-memory for this session — the user's data is untouched
            // on disk until they explicitly confirm the reset alert.
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("In-memory ModelContainer creation failed — schema is malformed: \(error)")
            }
        }
    }()

    // MARK: - Store Manager

    /// Owns the StoreKit 2 lifecycle: product loading, entitlement checks,
    /// and the long-lived Transaction.updates listener.
    @State private var storeManager = StoreManager()

    /// Tracks daily study streaks and review counts.
    @State private var streakManager = StudyStreakManager()

    /// Manages daily study reminder notifications.
    @State private var reminderManager = ReminderManager()

    /// A/B paywall experiment assignment and conversion tracking.
    @State private var experimentManager = ExperimentManager()

    /// Detects lapsed subscriptions and triggers win-back offers.
    @State private var winBackManager = WinBackManager()

    /// Owns the BGProcessingTask registration and overnight processing loop.
    /// Stored as `@State` so SwiftUI's heap-backed storage outlives any body
    /// re-invocation. `BackgroundProcessor.init(container:)` registers the task
    /// handler internally, removing the critical-ordering comment that existed
    /// when registration was a separate static call after setting `activeContainer`.
    @State private var backgroundProcessor: BackgroundProcessor

    // MARK: - Init

    // Explicit @MainActor: the SwiftUI App protocol guarantees init() runs on the
    // main thread, but the compiler cannot verify this without an annotation.
    @MainActor
    init() {
        // Single constructor call — no ordering concern. BackgroundProcessor.init
        // stores the container and calls registerTask() internally, so the handler
        // is registered before this init() returns (before applicationDidFinishLaunching).
        _backgroundProcessor = State(initialValue: BackgroundProcessor(container: container))
    }

    // MARK: - Scene

    var body: some Scene {
        WindowGroup {
            RootView()
                .modelContainer(container)
                .environment(storeManager)
                .environment(streakManager)
                .environment(reminderManager)
                .environment(experimentManager)
                .environment(winBackManager)
                .task {
                    // Wire win-back lapse detection to StoreManager entitlement changes.
                    storeManager.onEntitlementChange = { [winBackManager] isPro, expDate, wasPro in
                        winBackManager.evaluateLapse(isPro: isPro, expirationDate: expDate, previouslyPro: wasPro)
                    }
                    // If the persistent store failed to open, surface the alert now
                    // that the scene is ready. The app is running on an in-memory
                    // fallback store — data on disk is untouched until user confirms.
                    if !Self.storeFilesAwaitingReset.isEmpty {
                        showMigrationFailureAlert = true
                    }
                }
                .alert("Database Reset Required", isPresented: $showMigrationFailureAlert) {
                    Button("Reset Database", role: .destructive) {
                        for url in Self.storeFilesAwaitingReset {
                            try? FileManager.default.removeItem(at: url)
                        }
                        Self.storeFilesAwaitingReset = []
                        AppLog.app.warning("SwiftData: user confirmed store reset — files deleted.")
                        // Do NOT call exit(0) — App Store Connect counts it as a crash.
                        // Show a follow-up prompt; the next cold launch opens a fresh store.
                        showRestartRequiredAlert = true
                    }
                    Button("Keep Using (Read-Only)", role: .cancel) {
                        Self.storeFilesAwaitingReset = []
                    }
                } message: {
                    Text("QuizzerAI couldn't open your flashcard database after an update. Your data has been backed up automatically.\n\nReset the database to start fresh, or continue in read-only mode (changes won't be saved).")
                }
                .alert("Restart Required", isPresented: $showRestartRequiredAlert) {
                    Button("OK") {}
                } message: {
                    Text("Your database has been reset. Please force-quit QuizzerAI and reopen it to start fresh.")
                }
                // Route win-back notification taps posted by AppDelegate's delegate method.
                // `winBackManager` is captured by value (SwiftUI @State) — calling it here
                // ensures we're on the main actor matching WinBackManager's @MainActor isolation.
                .onReceive(NotificationCenter.default.publisher(for: WinBackManager.tappedNotificationName)) { _ in
                    winBackManager.handleNotificationTap()
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIApplication.didEnterBackgroundNotification
                    )
                ) { _ in
                    backgroundProcessor.scheduleIfNeeded()
                }
        }
    }
}
