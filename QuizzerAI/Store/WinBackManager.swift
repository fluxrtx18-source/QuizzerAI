import Foundation
import UserNotifications
import Observation
import os

// MARK: - Win-Back Manager

/// Detects lapsed Pro subscribers and schedules local win-back notifications
/// with a special re-subscribe offer.
///
/// ## How It Works
/// 1. On every `refreshEntitlements()`, StoreManager calls `evaluateLapse(isPro:expirationDate:)`
/// 2. If the user was Pro but is no longer → a lapse is recorded
/// 3. A local notification is scheduled for 3 days after lapse ("We miss you!")
/// 4. A second notification fires at 7 days ("Special offer just for you")
/// 5. When the user opens the app during a lapse, `shouldShowWinBack` is `true`
/// 6. The app presents `WinBackOfferView` with a promotional offer
///
/// ## Without Push Notifications
/// This uses local notifications only — no APNs server required. The trade-off
/// is that notifications only fire if the app has been launched at least once
/// since the lapse (to schedule them). For most users who lapse mid-subscription
/// period, the app was recently active, so scheduling succeeds.
@Observable
@MainActor
final class WinBackManager {

    // MARK: - State

    /// `true` when a lapsed subscriber should see the win-back offer.
    private(set) var shouldShowWinBack = false

    /// The date when the subscription lapsed. `nil` if user never lapsed.
    private(set) var lapsedDate: Date?

    /// Whether the win-back offer has already been shown this lapse cycle.
    private(set) var offerShown: Bool

    /// Days since the subscription lapsed (0 if not lapsed).
    var daysSinceLapse: Int {
        guard let lapsed = lapsedDate else { return 0 }
        return Calendar.current.dateComponents([.day], from: lapsed, to: Date.now).day ?? 0
    }

    // MARK: - Notification IDs / Category

    private enum NotificationID {
        static let gentle   = "com.quizzerai.winback.gentle"
        static let offer    = "com.quizzerai.winback.offer"
    }

    /// UNNotificationCategory identifier shared between both win-back notifications
    /// and the UNUserNotificationCenterDelegate tap handler in AppDelegate.
    /// The category must match exactly; sharing the constant prevents typo bugs.
    static let notificationCategory = "com.quizzerai.winback"

    /// Posted via NotificationCenter by AppDelegate when the user taps a win-back
    /// notification. Avoids coupling AppDelegate to WinBackManager directly.
    static let tappedNotificationName = Notification.Name("com.quizzerai.winback-tapped")

    // MARK: - Notification Delays

    private enum NotificationDelay {
        /// 3 days after lapse — gentle "we miss you" reminder.
        static let gentle: TimeInterval = 3 * 24 * 60 * 60
        /// 7 days after lapse — special re-subscribe offer.
        static let offer:  TimeInterval = 7 * 24 * 60 * 60
    }

    // MARK: - Keychain Keys

    /// Stored in Keychain (not UserDefaults) so they survive app reinstalls.
    /// A reinstalling user who has lapsed should still be treated as lapsed —
    /// wiping the state would let them fraudulently reset their win-back cycle.
    private enum KeychainKey {
        static let lapsedDate = "winback_lapsed_date"
        static let offerShown = "winback_offer_shown"
    }

    // MARK: - Init

    init() {
        // Restore lapsed date from Keychain.
        // Migrate legacy UserDefaults value on first run, then remove it.
        if let ts = KeychainHelper.getDouble(forKey: KeychainKey.lapsedDate), ts > 0 {
            self.lapsedDate = Date(timeIntervalSince1970: ts)
        } else if let ts = UserDefaults.standard.object(forKey: UserDefaultsKeys.subscriptionLapsedDate) as? Double, ts > 0 {
            // One-time migration from UserDefaults → Keychain
            KeychainHelper.setDouble(ts, forKey: KeychainKey.lapsedDate)
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.subscriptionLapsedDate)
            self.lapsedDate = Date(timeIntervalSince1970: ts)
        } else {
            self.lapsedDate = nil
        }

        // Restore offer-shown flag from Keychain, migrating from UserDefaults if needed.
        //
        // Guard with `object(forKey:) != nil` — NOT `bool(forKey:)`. UserDefaults
        // returns `false` for a missing key, making a fresh install and a genuine
        // stored-false value indistinguishable. Without this guard, every cold launch
        // on a device where this key was never set writes `false` to the Keychain,
        // wasting a Keychain round-trip and obscuring whether migration actually ran.
        if let shown = KeychainHelper.getBool(forKey: KeychainKey.offerShown) {
            self.offerShown = shown
        } else if UserDefaults.standard.object(forKey: UserDefaultsKeys.winBackOfferShown) != nil {
            // One-time migration: key exists in UserDefaults — copy to Keychain, then remove.
            let legacy = UserDefaults.standard.bool(forKey: UserDefaultsKeys.winBackOfferShown)
            KeychainHelper.setBool(legacy, forKey: KeychainKey.offerShown)
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.winBackOfferShown)
            self.offerShown = legacy
        } else {
            // Fresh install — no prior value anywhere; default to false without writing.
            self.offerShown = false
        }
    }

    // MARK: - Lapse Evaluation

    /// Called by StoreManager after every entitlement refresh.
    ///
    /// - Parameters:
    ///   - isPro: Whether the user currently has an active Pro entitlement
    ///   - expirationDate: The subscription expiration date (nil for lifetime/non-sub)
    ///   - previouslyPro: Whether the user was Pro in the previous check
    @MainActor
    func evaluateLapse(isPro: Bool, expirationDate: Date?, previouslyPro: Bool) {
        if previouslyPro && !isPro {
            // Just lapsed — record the moment
            let now = Date.now
            lapsedDate = now
            offerShown = false
            shouldShowWinBack = true

            KeychainHelper.setDouble(now.timeIntervalSince1970, forKey: KeychainKey.lapsedDate)
            KeychainHelper.setBool(false, forKey: KeychainKey.offerShown)

            scheduleWinBackNotifications()
            AppLog.store.info("WinBack: lapse detected, notifications scheduled")

        } else if isPro && lapsedDate != nil {
            // Re-subscribed — clear the lapse
            clearLapse()
            AppLog.store.info("WinBack: user re-subscribed, lapse cleared")

        } else if !isPro && lapsedDate != nil && !offerShown && !shouldShowWinBack {
            // Still lapsed and hasn't seen the offer yet.
            // Guard on !shouldShowWinBack prevents re-setting on every entitlement
            // refresh — once true it stays true until markOfferShown() clears it.
            shouldShowWinBack = true
        }
    }

    /// Call when the win-back offer view has been presented.
    func markOfferShown() {
        offerShown = true
        shouldShowWinBack = false
        KeychainHelper.setBool(true, forKey: KeychainKey.offerShown)
    }

    /// Called by AppDelegate when the user taps a win-back notification.
    ///
    /// Bridged via `NotificationCenter` to avoid coupling AppDelegate directly to
    /// this manager. Sets `shouldShowWinBack = true` so RootView presents the offer
    /// on the next body evaluation — idempotent if the offer is already visible.
    func handleNotificationTap() {
        guard lapsedDate != nil, !offerShown else { return }
        shouldShowWinBack = true
        AppLog.store.info("WinBack: notification tap received — showing offer")
    }

    /// Clears lapse state after re-subscription or manual reset.
    func clearLapse() {
        lapsedDate = nil
        offerShown = false
        shouldShowWinBack = false

        KeychainHelper.remove(forKey: KeychainKey.lapsedDate)
        KeychainHelper.remove(forKey: KeychainKey.offerShown)

        cancelWinBackNotifications()
    }

    // MARK: - Local Notifications

    /// Retained so rapid `evaluateLapse` calls don't spawn unbounded concurrent
    /// auth-check tasks, and so the in-flight task can be cancelled if needed.
    @ObservationIgnored private var notificationScheduleTask: Task<Void, Never>?

    /// Schedules two win-back notifications:
    /// - Day 3: Gentle "we miss you" reminder
    /// - Day 7: Special offer with urgency
    private func scheduleWinBackNotifications() {
        // Cancel any in-flight auth check before spawning a new one.
        // Without this, rapid evaluateLapse() calls accumulate untracked concurrent
        // tasks that all access self on the main actor.
        notificationScheduleTask?.cancel()
        notificationScheduleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            guard settings.authorizationStatus == .authorized else {
                AppLog.store.info("WinBack: notifications not authorized, skipping schedule")
                return
            }
            await scheduleWinBackNotificationsAuthorized()
        }
    }

    private func scheduleWinBackNotificationsAuthorized() async {
        let center = UNUserNotificationCenter.current()
        // Cancel any existing win-back notifications first
        cancelWinBackNotifications()

        // Day 3: Gentle reminder
        let gentleContent = UNMutableNotificationContent()
        gentleContent.title = "Your flashcards miss you! 📚"
        gentleContent.body = "You have cards waiting for review. Keep your study streak alive!"
        gentleContent.sound = .default
        // userInfo["action"] lets AppDelegate route taps to WinBackManager without
        // needing a direct reference. categoryIdentifier enables UNNotificationAction
        // extensions (e.g. "Resubscribe" button) in a future release.
        gentleContent.userInfo = ["action": "winback"]
        gentleContent.categoryIdentifier = WinBackManager.notificationCategory

        let gentleTrigger = UNTimeIntervalNotificationTrigger(
            timeInterval: NotificationDelay.gentle,
            repeats: false
        )

        let gentleRequest = UNNotificationRequest(
            identifier: NotificationID.gentle,
            content: gentleContent,
            trigger: gentleTrigger
        )

        // Day 7: Special offer
        let offerContent = UNMutableNotificationContent()
        offerContent.title = "Special offer just for you ✨"
        offerContent.body = "Come back to QuizzerAI Pro — we have a special deal waiting for you."
        offerContent.sound = .default
        offerContent.userInfo = ["action": "winback"]
        offerContent.categoryIdentifier = WinBackManager.notificationCategory

        let offerTrigger = UNTimeIntervalNotificationTrigger(
            timeInterval: NotificationDelay.offer,
            repeats: false
        )

        let offerRequest = UNNotificationRequest(
            identifier: NotificationID.offer,
            content: offerContent,
            trigger: offerTrigger
        )

        do { try await center.add(gentleRequest) } catch {
            AppLog.store.warning("WinBack gentle notification failed: \(error.localizedDescription, privacy: .public)")
        }
        do { try await center.add(offerRequest) } catch {
            AppLog.store.warning("WinBack offer notification failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Cancels any pending win-back notifications.
    private func cancelWinBackNotifications() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [NotificationID.gentle, NotificationID.offer]
        )
    }
}
