import Foundation
import UserNotifications
import os

/// Manages daily study reminder notifications.
///
/// Stores preference in UserDefaults. When enabled, schedules a repeating
/// local notification at the user's chosen time. Adapts content to streak state.
@Observable @MainActor
final class ReminderManager {

    // MARK: - Keys

    private enum Keys {
        static let isEnabled = "reminder_isEnabled"
        static let hour = "reminder_hour"
        static let minute = "reminder_minute"
    }

    private static let notificationID       = "com.quizzerai.daily-reminder"
    /// Category identifier for daily reminder notifications. Must be registered
    /// in AppDelegate alongside `WinBackManager.notificationCategory` so that
    /// future "Snooze" / "Mark studied" actions can be added without backfilling
    /// existing scheduled notifications. iOS 16.4+ logs a mismatch warning when
    /// a notification arrives with a category that was not registered.
    static let notificationCategory        = "com.quizzerai.reminder-category"

    // MARK: - State

    /// Guards against `isEnabled.didSet` firing during `init()` when the stored
    /// value is restored from UserDefaults — which would redundantly reschedule
    /// a notification the OS already holds from the previous launch.
    private var isInitialized = false

    /// Retained so the init-time permission check can be cancelled (e.g. in tests
    /// or during onboarding teardown) rather than continuing against a stale context.
    @ObservationIgnored private var initTask: Task<Void, Never>?

    /// Retained so rapid `scheduleReminder()` calls (e.g. two quick `isEnabled` didSet
    /// firings, or time-picker dragging) cancel the in-flight auth-check task before
    /// spawning a new one. Without this, each call spawns an untracked concurrent Task
    /// — all of them call `scheduleReminderAuthorized()` and fight over the
    /// `UNUserNotificationCenter` pending list. Mirrors `WinBackManager.notificationScheduleTask`.
    @ObservationIgnored private var scheduleTask: Task<Void, Never>?

    /// Whether daily reminders are enabled.
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.isEnabled)
            guard isInitialized else { return }
            if isEnabled { scheduleReminder() } else { cancelReminder() }
        }
    }

    /// Hour component of the reminder time (0–23).
    var reminderHour: Int {
        didSet {
            UserDefaults.standard.set(reminderHour, forKey: Keys.hour)
            if isEnabled { scheduleReminder() }
        }
    }

    /// Minute component of the reminder time (0–59).
    var reminderMinute: Int {
        didSet {
            UserDefaults.standard.set(reminderMinute, forKey: Keys.minute)
            if isEnabled { scheduleReminder() }
        }
    }

    /// The reminder time as a Date (for DatePicker binding).
    var reminderTime: Date {
        get {
            var components = DateComponents()
            components.hour = reminderHour
            components.minute = reminderMinute
            return Calendar.current.date(from: components) ?? Date.now
        }
        set {
            let components = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            reminderHour = components.hour ?? 20
            reminderMinute = components.minute ?? 0
        }
    }

    /// Whether notification permission has been granted.
    private(set) var permissionGranted: Bool = false

    // MARK: - Init

    init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.bool(forKey: Keys.isEnabled)
        self.reminderHour = defaults.object(forKey: Keys.hour) as? Int ?? 20    // default 8 PM
        self.reminderMinute = defaults.object(forKey: Keys.minute) as? Int ?? 0

        isInitialized = true
        // Store the handle so the task is cancellable (e.g. in tests, or if the
        // manager is torn down before the permission check completes).
        // @MainActor: ReminderManager is @MainActor; the annotation ensures the
        // task body doesn't cross actor boundaries when accessing self.
        initTask = Task { @MainActor [weak self] in
            await self?.checkPermission()
        }
    }

    deinit {
        initTask?.cancel()
    }

    // MARK: - Permission

    /// Request notification permission. Returns true if granted.
    @MainActor
    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            // `.badge` omitted: no code in the app calls setBadgeCount / applicationIconBadgeNumber,
            // so requesting badge permission is unjustified under App Store review guidelines
            // and would generate a privacy label mismatch. Re-add when badge counts are implemented.
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            permissionGranted = granted
            return granted
        } catch {
            return false
        }
    }

    /// Check current authorization status without prompting.
    @MainActor
    func checkPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permissionGranted = settings.authorizationStatus == .authorized
    }

    // MARK: - Schedule

    /// Schedules (or reschedules) the daily reminder notification.
    ///
    /// Mirrors `WinBackManager.scheduleWinBackNotifications()`: auth is checked
    /// inline via an async Task rather than relying on the cached `permissionGranted`
    /// flag, which may not yet be set if the Task in `init()` hasn't completed.
    /// Calling `removePendingNotificationRequests` before the auth check could cancel
    /// a valid reminder on a path where auth is still being verified — the guard
    /// prevents that by confirming authorization first.
    func scheduleReminder() {
        scheduleTask?.cancel()
        scheduleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            guard settings.authorizationStatus == .authorized else {
                AppLog.app.info("ReminderManager: notifications not authorized — skipping schedule")
                return
            }
            await scheduleReminderAuthorized()
        }
    }

    private func scheduleReminderAuthorized() async {
        let center = UNUserNotificationCenter.current()

        // Remove existing before rescheduling
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])

        let content = UNMutableNotificationContent()
        content.title = "Time to study! 📚"
        content.body = "A quick review keeps your memory sharp. Open QuizzerAI and crush today's cards."
        content.sound = .default
        // Set category so the system can associate future actions (Snooze, Mark studied)
        // and to avoid iOS 16.4+ mismatch warnings when other categories are registered.
        content.categoryIdentifier = Self.notificationCategory

        var dateComponents = DateComponents()
        dateComponents.hour = reminderHour
        dateComponents.minute = reminderMinute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.notificationID,
            content: content,
            trigger: trigger
        )

        do {
            try await center.add(request)
        } catch {
            AppLog.app.warning("Failed to schedule reminder: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Cancels any pending reminder notifications.
    func cancelReminder() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }
}
