import Testing
import Foundation
@testable import QuizzerAI

// MARK: - StudyStreakManager Tests
//
// Covers day-rollover, consecutive-day, missed-day, same-day, dailyProgress,
// goalReached, longestStreak tracking, and dailyGoal persistence.
//
// ISOLATION: Each test gets a fresh struct instance (Swift Testing creates a new
// instance per test function). `init()` clears all `streak_*` UserDefaults keys
// before the manager under test is created, preventing cross-test contamination
// from persisted streak state.
//
// DATE SIMULATION: StudyStreakManager calls `Date()` internally and computes
// `startOfDay`. We inject past dates via UserDefaults before manager init so the
// manager's own `refreshDayRollover()` sees a realistic "yesterday vs today" gap.
// We use `addingTimeInterval` rather than `Calendar` arithmetic here to keep
// the test helper pure and free of the same fixed-cal dependency being tested.

@Suite("StudyStreakManager", .serialized)
@MainActor
struct StudyStreakManagerTests {

    // MARK: - Keys (mirroring private Keys enum in StudyStreakManager)
    private enum K {
        static let currentStreak   = "streak_currentStreak"
        static let longestStreak   = "streak_longestStreak"
        static let lastStudyDate   = "streak_lastStudyDate"
        static let todayReviewCount = "streak_todayReviewCount"
        static let dailyGoal       = "streak_dailyGoal"
    }

    // MARK: - Per-test isolation

    /// Runs before every test — Swift Testing creates a fresh struct per test.
    /// Wipes every key StudyStreakManager touches so no prior test can bleed state.
    init() {
        let d = UserDefaults.standard
        d.removeObject(forKey: K.currentStreak)
        d.removeObject(forKey: K.longestStreak)
        d.removeObject(forKey: K.lastStudyDate)
        d.removeObject(forKey: K.todayReviewCount)
        d.removeObject(forKey: K.dailyGoal)
    }

    // MARK: - Helpers

    /// Seeds a Date into UserDefaults so the manager loads it as `lastStudyDate`.
    private func seedLastStudy(_ date: Date) {
        UserDefaults.standard.set(date, forKey: K.lastStudyDate)
    }

    private func seedCurrentStreak(_ n: Int) {
        UserDefaults.standard.set(n, forKey: K.currentStreak)
    }

    private func seedTodayReviewCount(_ n: Int) {
        UserDefaults.standard.set(n, forKey: K.todayReviewCount)
    }

    /// Returns a Date that `startOfDay` places on the previous calendar day.
    ///
    /// Uses `Calendar.date(byAdding:)` instead of `addingTimeInterval(-86_400)` to
    /// be DST-safe: on clock-fall-back nights the day is 90 000 s long, so subtracting
    /// 86 400 s lands on the same calendar day, breaking `daysBetween == 1` assertions.
    private var yesterday: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: Date())!
    }

    /// Returns a Date that `startOfDay` places two calendar days ago.
    private var twoDaysAgo: Date {
        Calendar.current.date(byAdding: .day, value: -2, to: Date())!
    }

    // MARK: - Fresh state

    @Test("Fresh manager has zero streak, zero reviews, default goal 10")
    func freshManagerDefaults() {
        let mgr = StudyStreakManager()
        #expect(mgr.currentStreak   == 0)
        #expect(mgr.longestStreak   == 0)
        #expect(mgr.todayReviewCount == 0)
        #expect(mgr.dailyGoal       == 10)
    }

    // MARK: - First-ever review

    @Test("First ever recordReview sets currentStreak to 1")
    func firstEverReviewSetsStreak() {
        let mgr = StudyStreakManager()
        mgr.recordReview()
        #expect(mgr.currentStreak    == 1)
        #expect(mgr.longestStreak    == 1)
        #expect(mgr.todayReviewCount == 1)
    }

    // MARK: - Same-day reviews

    @Test("Second same-day review increments count but does not change streak")
    func sameDaySecondReviewDoesNotBumpStreak() {
        // Seed lastStudyDate = today with 1 review already recorded
        seedLastStudy(Date())
        seedCurrentStreak(1)
        seedTodayReviewCount(1)

        let mgr = StudyStreakManager()
        // rollover should NOT fire (same day) — streak and review count unchanged so far
        #expect(mgr.currentStreak    == 1)
        #expect(mgr.todayReviewCount == 1)

        mgr.recordReview()
        // Still same day — todayReviewCount was 1 at review time, so streak gate skipped
        #expect(mgr.currentStreak    == 1, "Same-day review must not extend streak")
        #expect(mgr.todayReviewCount == 2)
    }

    @Test("Multiple same-day reviews keep streak at 1")
    func multipleSameDayReviews() {
        let mgr = StudyStreakManager()
        mgr.recordReview()
        mgr.recordReview()
        mgr.recordReview()
        #expect(mgr.currentStreak    == 1)
        #expect(mgr.todayReviewCount == 3)
    }

    // MARK: - Consecutive-day extension

    @Test("Review after exactly 1 day gap extends streak")
    func consecutiveDayExtendsStreak() {
        seedLastStudy(yesterday)
        seedCurrentStreak(1)
        // todayReviewCount in defaults is 0 (wiped by init()); rollover fires but
        // daysBetween == 1, so no streak reset. recordReview then bumps it.

        let mgr = StudyStreakManager()
        // After rollover: todayReviewCount was reset to 0, streak unchanged at 1
        #expect(mgr.currentStreak    == 1)
        #expect(mgr.todayReviewCount == 0)

        mgr.recordReview()
        #expect(mgr.currentStreak    == 2, "Consecutive day must extend streak")
        #expect(mgr.todayReviewCount == 1)
    }

    @Test("Consecutive extension also updates longestStreak when currentStreak exceeds it")
    func consecutiveDayUpdatesLongestStreak() {
        UserDefaults.standard.set(3, forKey: K.longestStreak)
        seedCurrentStreak(3)
        seedLastStudy(yesterday)

        let mgr = StudyStreakManager()
        mgr.recordReview()
        #expect(mgr.currentStreak == 4)
        #expect(mgr.longestStreak == 4, "longestStreak must track the new high")
    }

    @Test("longestStreak is not reduced when currentStreak is shorter")
    func longestStreakNotReduced() {
        UserDefaults.standard.set(10, forKey: K.longestStreak)
        seedCurrentStreak(2)
        seedLastStudy(yesterday)

        let mgr = StudyStreakManager()
        mgr.recordReview()
        #expect(mgr.currentStreak == 3)
        #expect(mgr.longestStreak == 10, "Existing record must be preserved")
    }

    // MARK: - Missed day (streak reset)

    @Test("Review after 2-day gap resets currentStreak to 1 (not 0)")
    func missedDayResetsStreak() {
        seedLastStudy(twoDaysAgo)
        seedCurrentStreak(5)

        let mgr = StudyStreakManager()
        // refreshDayRollover fires in init: daysBetween = 2 > 1, so currentStreak → 0
        #expect(mgr.currentStreak    == 0, "Rollover must zero streak after 2-day gap")
        #expect(mgr.todayReviewCount == 0, "Rollover must zero review count")

        mgr.recordReview()
        #expect(mgr.currentStreak    == 1, "First review after a break restarts streak at 1")
        #expect(mgr.todayReviewCount == 1)
    }

    @Test("Review after 3-day gap resets streak to 1")
    func threeDayGapResetsStreak() {
        let threeDaysAgo = Date().addingTimeInterval(-3 * 86_400)
        seedLastStudy(threeDaysAgo)
        seedCurrentStreak(7)

        let mgr = StudyStreakManager()
        mgr.recordReview()
        #expect(mgr.currentStreak == 1)
    }

    // MARK: - Day rollover (review count reset without streak reset)

    @Test("Day rollover resets todayReviewCount without changing a valid 1-day streak")
    func dayRolloverResetsReviewCountOnly() {
        // Simulates: user reviewed yesterday (1-day gap), had 5 reviews recorded
        seedLastStudy(yesterday)
        seedCurrentStreak(2)
        seedTodayReviewCount(5) // stale value that rollover must clear

        let mgr = StudyStreakManager()
        // init() calls refreshDayRollover() — today > lastDay, daysBetween == 1
        #expect(mgr.todayReviewCount == 0, "Rollover must reset stale review count")
        #expect(mgr.currentStreak    == 2, "1-day gap must not reset streak during rollover")
    }

    @Test("Day rollover with > 1 day gap zeros streak before recordReview")
    func rolloverZerosStreakForBigGap() {
        seedLastStudy(twoDaysAgo)
        seedCurrentStreak(8)
        seedTodayReviewCount(3)

        let mgr = StudyStreakManager()
        #expect(mgr.currentStreak    == 0)
        #expect(mgr.todayReviewCount == 0)
    }

    // MARK: - dailyProgress

    @Test("dailyProgress is 0 when no reviews yet")
    func dailyProgressZero() {
        let mgr = StudyStreakManager()
        #expect(mgr.dailyProgress == 0.0)
    }

    @Test("dailyProgress is 0.5 at half the goal")
    func dailyProgressHalf() {
        let mgr = StudyStreakManager()
        // goal is 10 by default; 5 reviews → 0.5
        for _ in 0 ..< 5 { mgr.recordReview() }
        #expect(mgr.dailyProgress == 0.5)
    }

    @Test("dailyProgress is capped at 1.0 when reviews exceed goal")
    func dailyProgressCapped() {
        UserDefaults.standard.set(3, forKey: K.dailyGoal) // goal = 3
        let mgr = StudyStreakManager()
        for _ in 0 ..< 5 { mgr.recordReview() } // 5 > 3
        #expect(mgr.dailyProgress == 1.0, "dailyProgress must never exceed 1")
    }

    @Test("dailyProgress returns 0 when dailyGoal is 0 (guard prevents divide-by-zero)")
    func dailyProgressZeroGoal() {
        UserDefaults.standard.set(0, forKey: K.dailyGoal)
        let mgr = StudyStreakManager()
        #expect(mgr.dailyProgress == 0.0)
    }

    // MARK: - goalReached

    @Test("goalReached is false when no reviews")
    func goalReachedFalseInitially() {
        let mgr = StudyStreakManager()
        #expect(mgr.goalReached == false)
    }

    @Test("goalReached becomes true when todayReviewCount equals dailyGoal")
    func goalReachedAtExactGoal() {
        UserDefaults.standard.set(3, forKey: K.dailyGoal)
        let mgr = StudyStreakManager()
        for _ in 0 ..< 3 { mgr.recordReview() }
        #expect(mgr.goalReached == true)
    }

    @Test("goalReached is true when todayReviewCount exceeds dailyGoal")
    func goalReachedAboveGoal() {
        UserDefaults.standard.set(2, forKey: K.dailyGoal)
        let mgr = StudyStreakManager()
        for _ in 0 ..< 5 { mgr.recordReview() }
        #expect(mgr.goalReached == true)
    }

    // T2 — goalReached when dailyGoal == 0
    //
    // goalReached = todayReviewCount >= dailyGoal. When dailyGoal == 0 this is
    // 0 >= 0 = true — vacuously met. This is INTENTIONAL: a zero goal means
    // "no daily target configured". Treating it as permanently reached suppresses
    // the "X more to go" nudge in the UI without requiring a special nil state.
    // The paired dailyProgress == 0.0 for the same case keeps the progress ring
    // hidden (guard dailyGoal > 0 else { return 0 }). Both behaviours are
    // asymmetric by design — this test documents and locks in that contract.
    @Test("goalReached is true (vacuously) when dailyGoal is 0 — intentional design")
    func goalReachedWithZeroGoal() {
        UserDefaults.standard.set(0, forKey: K.dailyGoal)
        let mgr = StudyStreakManager()
        #expect(mgr.goalReached == true,
                "0 >= 0 must be true — zero goal means no target, treated as permanently met")
        // Paired invariant: dailyProgress is 0.0 for the same state (not 1.0).
        // The UI should show no progress ring and no goal-nudge when dailyGoal == 0.
        #expect(mgr.dailyProgress == 0.0,
                "dailyProgress must return 0 when dailyGoal is 0 (divide-by-zero guard)")
    }

    // MARK: - dailyGoal persistence

    @Test("Changing dailyGoal persists to UserDefaults immediately")
    func dailyGoalPersists() {
        let mgr = StudyStreakManager()
        mgr.dailyGoal = 20
        let stored = UserDefaults.standard.object(forKey: K.dailyGoal) as? Int
        #expect(stored == 20)
    }

    @Test("Manager loads saved dailyGoal from UserDefaults on init")
    func dailyGoalRestoredFromDefaults() {
        UserDefaults.standard.set(15, forKey: K.dailyGoal)
        let mgr = StudyStreakManager()
        #expect(mgr.dailyGoal == 15)
    }

    // MARK: - Persistence round-trip

    @Test("recordReview persists streak and review count to UserDefaults")
    func recordReviewPersistsState() {
        let mgr = StudyStreakManager()
        mgr.recordReview()
        mgr.recordReview()

        let storedStreak  = UserDefaults.standard.integer(forKey: K.currentStreak)
        let storedReviews = UserDefaults.standard.integer(forKey: K.todayReviewCount)
        #expect(storedStreak  == 1)
        #expect(storedReviews == 2)
    }

    // MARK: - Crash-between-persist recovery (T3)
    //
    // The code comment in recordReview() describes this invariant but no test exercised it:
    //
    //   "If the app is killed between `todayReviewCount += 1` and `persist()` at the
    //    end of this function, the on-disk count will be one less than reality."
    //
    // On cold launch, init() calls refreshDayRollover():
    //   • lastStudyDate == today  →  today > lastDay is false  →  returns 0
    //   • daysSinceLastStudy == 0  →  the `if > 0` branch does NOT fire  →  no reset
    //
    // Then in the first recordReview() call:
    //   • daysBetween == 0
    //   • todayReviewCount was n-1 (NOT 0)  →  streak gate skipped
    //   • todayReviewCount increments back to n  →  correct recovery
    //
    // The streak is fully preserved; only the one lost review count is re-derived.

    @Test("Crash recovery: lastStudyDate=today, todayReviewCount=n-1 resumes correctly without streak change")
    func crashBetweenPersistSameDayRecovery() {
        // Seed: user had 3 reviews persisted today; crash occurred before the 4th
        // persist() completed — todayReviewCount on disk is 3, lastStudyDate is today.
        seedLastStudy(Date())          // today — crash was during today's session
        seedCurrentStreak(5)
        seedTodayReviewCount(3)        // n-1: the 4th increment never reached disk

        let mgr = StudyStreakManager()
        // init(): refreshDayRollover returns 0 (same day) — no rollover, no streak mutation
        #expect(mgr.todayReviewCount == 3,
                "Manager must load the stale count without triggering a rollover")
        #expect(mgr.currentStreak    == 5,
                "Streak must be preserved unchanged after same-day crash")

        mgr.recordReview()
        // daysBetween == 0, todayReviewCount was 3 ≠ 0 → streak gate skipped entirely
        #expect(mgr.todayReviewCount == 4,
                "Post-crash review must resume counting from the last persisted value (3→4)")
        #expect(mgr.currentStreak    == 5,
                "Streak must remain unchanged — no streak extension on same-day recovery")
    }

    @Test("Crash recovery: only one review lost — subsequent same-day reviews continue normally")
    func crashRecoveryContinuesNormally() {
        seedLastStudy(Date())
        seedCurrentStreak(3)
        seedTodayReviewCount(1)   // crash after 1st review of the day

        let mgr = StudyStreakManager()
        mgr.recordReview()   // recovery: 1 → 2
        mgr.recordReview()   // 2 → 3
        mgr.recordReview()   // 3 → 4

        #expect(mgr.todayReviewCount == 4,
                "Reviews after crash recovery must accumulate normally")
        #expect(mgr.currentStreak    == 3,
                "Streak must remain unchanged throughout same-day session recovery")
    }
}
