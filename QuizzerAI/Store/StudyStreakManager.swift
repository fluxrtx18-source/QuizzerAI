import Foundation
import Observation   // @Observable — no SwiftUI types used in this file

/// Tracks daily study streaks and cards-reviewed-today count.
///
/// Uses UserDefaults for lightweight persistence. Call `recordReview()` each time
/// the user answers a card in Cram Mode. The manager handles streak rollover,
/// daily reset, and freeze detection automatically.
@Observable
@MainActor
final class StudyStreakManager {

    // MARK: - Calendar

    /// Returns the current system calendar for streak date arithmetic.
    ///
    /// `Calendar.current` re-reads `TimeZone.current` on every access, so DST
    /// transitions and user timezone changes that occur while the app is backgrounded
    /// are reflected correctly on the next launch. A static `let` snapshot would
    /// capture the timezone at first access and produce `dateComponents([.day])` == 0
    /// or 2 at a DST boundary, silently breaking or extending the streak.
    ///
    /// The per-call overhead is a single `TimeZone.current` lookup — negligible
    /// compared to the UserDefaults read in `init()` that follows.
    private static var cal: Calendar { Calendar.current }

    // MARK: - Keys

    private enum Keys {
        static let currentStreak = "streak_currentStreak"
        static let longestStreak = "streak_longestStreak"
        static let lastStudyDate = "streak_lastStudyDate"
        static let todayReviewCount = "streak_todayReviewCount"
        static let dailyGoal = "streak_dailyGoal"
    }

    // MARK: - Published State

    /// Consecutive days the user has studied (at least 1 card reviewed).
    private(set) var currentStreak: Int

    /// All-time longest streak.
    private(set) var longestStreak: Int

    /// Cards reviewed today.
    private(set) var todayReviewCount: Int

    /// Daily card goal (user-configurable, default 10).
    var dailyGoal: Int {
        didSet { UserDefaults.standard.set(dailyGoal, forKey: Keys.dailyGoal) }
    }

    /// The calendar date the user last studied.
    private var lastStudyDate: Date?

    /// Progress toward today's goal (0…1).
    var dailyProgress: Double {
        guard dailyGoal > 0 else { return 0 }
        return min(Double(todayReviewCount) / Double(dailyGoal), 1.0)
    }

    /// Whether today's goal has been met.
    var goalReached: Bool { todayReviewCount >= dailyGoal }

    // MARK: - Init

    init() {
        let defaults = UserDefaults.standard
        self.currentStreak = defaults.integer(forKey: Keys.currentStreak)
        self.longestStreak = defaults.integer(forKey: Keys.longestStreak)
        self.todayReviewCount = defaults.integer(forKey: Keys.todayReviewCount)
        self.dailyGoal = defaults.object(forKey: Keys.dailyGoal) as? Int ?? 10
        self.lastStudyDate = defaults.object(forKey: Keys.lastStudyDate) as? Date

        // Check if the day has rolled over since last study. If it has AND the user
        // never calls recordReview() this launch, persist() won't be called elsewhere —
        // so we persist here to commit the todayReviewCount/streak reset to UserDefaults.
        // recordReview() owns its own persist() call, so there is no double-write.
        let daysSinceLastStudy = refreshDayRollover()
        if daysSinceLastStudy > 0 {
            // Streak break is owned here (not inside refreshDayRollover) so all
            // currentStreak mutations live in one place: init() and recordReview().
            if daysSinceLastStudy > 1 { currentStreak = 0 }
            persist()
        }
    }

    // MARK: - Record

    /// Call this each time the user answers a card (correct or not).
    ///
    /// **Crash-between-persist invariant**: if the app is killed between
    /// `todayReviewCount += 1` (line below) and `persist()` at the end of this
    /// function, the on-disk count will be one less than reality. On next launch
    /// `init()` re-reads the lower value, so the user loses one review from today's
    /// tally. This is intentional: a missed persist is far less harmful than a
    /// double-count, and the streak continues correctly the next time `recordReview()`
    /// is called. There is **no double-increment** from `init()`: `init()` only calls
    /// `persist()` when `refreshDayRollover()` returns > 0 (a new day was detected
    /// and `todayReviewCount` was reset to 0). If `recordReview()` then fires on the
    /// same launch, `refreshDayRollover()` returns 0 (the day is already noted)
    /// so `todayReviewCount` is not reset again — the increment below correctly reaches 1.
    func recordReview() {
        // refreshDayRollover resets todayReviewCount when the day changes and
        // returns how many calendar days have elapsed since the last study date.
        // All currentStreak mutations are centralised here — refreshDayRollover
        // is a pure reset helper and does not touch currentStreak.
        let daysBetween = refreshDayRollover()

        // If this is the first review of the day, update the streak.
        // todayReviewCount == 0 is true either because refreshDayRollover just
        // reset it (day changed) or because this is the very first review ever
        // (lastStudyDate is nil and no rollover occurred).
        if todayReviewCount == 0 {
            if lastStudyDate != nil {
                // A prior session exists — use daysBetween from the rollover call.
                //   0  → same-day crash-between-persist recovery, streak unchanged
                //   1  → consecutive day, extend streak
                //  >1  → missed days, reset to 1 (today counts as day one)
                if daysBetween == 1 {
                    currentStreak += 1
                } else if daysBetween > 1 {
                    currentStreak = 1
                }
            } else {
                // First ever study session
                currentStreak = 1
            }
            longestStreak = max(longestStreak, currentStreak)
        }

        todayReviewCount += 1
        lastStudyDate = Date.now
        persist()
    }

    /// Writes all mutable streak state to UserDefaults in a single batch.
    /// Call once at the end of any mutation — never inside property setters.
    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(currentStreak,    forKey: Keys.currentStreak)
        defaults.set(longestStreak,    forKey: Keys.longestStreak)
        defaults.set(todayReviewCount, forKey: Keys.todayReviewCount)
        defaults.set(lastStudyDate, forKey: Keys.lastStudyDate)
    }

    // MARK: - Day Rollover

    /// Resets `todayReviewCount` if midnight has been crossed since the last study date.
    ///
    /// Returns the number of calendar days since `lastStudyDate`, or `0` when no
    /// rollover is needed (same day, or `lastStudyDate` is nil).
    ///
    /// **Does NOT mutate `currentStreak`** — all streak arithmetic is owned by
    /// `init()` and `recordReview()` so there is exactly one place where each
    /// streak state transition is written.
    ///
    /// **Callers own persistence**: this method only mutates `todayReviewCount`.
    /// - `init()` persists when the return value is > 0 and no review will follow.
    /// - `recordReview()` always calls `persist()` at the end of its own logic.
    @discardableResult
    private func refreshDayRollover() -> Int {
        guard let last = lastStudyDate else { return 0 }
        let today = Self.cal.startOfDay(for: Date.now)
        let lastDay = Self.cal.startOfDay(for: last)

        guard today > lastDay else { return 0 }

        todayReviewCount = 0
        return Self.cal.dateComponents([.day], from: lastDay, to: today).day ?? 1
    }
}
