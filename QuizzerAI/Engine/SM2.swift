import Foundation

/// SM-2 spaced repetition algorithm (SuperMemo 2).
///
/// After each review, the user's answer quality (0–5) determines:
/// - Whether the card resets to "relearning" (quality < 3)
/// - The new ease factor (adjusts difficulty perception over time)
/// - The next review interval in days
///
/// Reference: https://www.supermemo.com/en/blog/application-of-a-computer-to-improve-the-results-obtained-in-working-with-the-supermemo-method
enum SM2 {

    struct Result {
        let newEaseFactor: Double
        let newIntervalDays: Double
        let nextReviewDate: Date
    }

    /// Computes the next review schedule for a card.
    ///
    /// - Parameters:
    ///   - quality: User's self-assessed recall quality (0–5).
    ///     - 0: Complete blackout
    ///     - 1: Wrong, but recognised the answer
    ///     - 2: Wrong, but answer felt easy to recall once seen
    ///     - 3: Correct with serious difficulty
    ///     - 4: Correct with some hesitation
    ///     - 5: Perfect recall
    ///   - currentEF: Current ease factor (default 2.5, minimum 1.3).
    ///   - currentInterval: Current interval in days (0 for new cards).
    ///   - successfulReviewsBefore: How many times the card has been successfully reviewed
    ///     prior to this session (i.e. `Flashcard.reviewCount` *before* incrementing).
    ///     This drives the graduated-interval warmup: 0→1 day, 1→6 days, 2+→interval×EF.
    /// - Returns: A `Result` containing the updated ease factor, interval, and next review date.
    static func schedule(
        quality: Int,
        currentEF: Double,
        currentInterval: Double,
        successfulReviewsBefore priorReviewCount: Int,
        reviewedAt: Date = Date.now
    ) -> Result {
        let q = Double(min(max(quality, 0), 5))

        // Ease factor adjustment:
        // EF' = EF + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02))
        let efDelta = 0.1 - (5.0 - q) * (0.08 + (5.0 - q) * 0.02)
        // Clamp to [1.3, 4.0]: the SM-2 spec defines 1.3 as the minimum to
        // prevent near-zero intervals; 4.0 is an upper bound to prevent EF
        // drifting to absurd values (e.g. 8.0+ after 100 perfect reviews),
        // which would produce multi-year review intervals that are never useful.
        let newEF = min(4.0, max(1.3, currentEF + efDelta))

        let newInterval: Double
        if q < 3 {
            // Failed recall → reset to beginning
            newInterval = 1
        } else if priorReviewCount == 0 {
            // First ever successful review → review again tomorrow
            newInterval = 1
        } else if priorReviewCount == 1 {
            // Second successful review → SM-2 spec: 6 days
            newInterval = 6
        } else {
            // Subsequent reviews: previous interval × ease factor, minimum 1 day.
            // Without the floor, a card whose intervalDays is 0 (e.g. from a data
            // migration or an unexpected code path) would produce newInterval = 0,
            // making nextReviewDate = Date() — the card becomes permanently due and
            // never escapes the "due now forever" trap regardless of review quality.
            newInterval = max(1, currentInterval * newEF)
        }

        // Round before truncation: `Int(newInterval * 86400)` truncates fractional
        // seconds, which for a 1.5-day interval (129 600.x s) would silently shorten
        // the schedule. `.rounded()` preserves sub-second precision to ≤0.5 s.
        // `reviewedAt` is injected (defaulting to `Date()`) so this function is
        // pure-testable: tests can pass a fixed date and assert exact nextReviewDate
        // values without mocking system clock or using imprecise date ranges.
        let nextDate = Calendar.current.date(
            byAdding: .second,
            value: Int((newInterval * 86400).rounded()),
            to: reviewedAt
        ) ?? reviewedAt.addingTimeInterval(newInterval * 86400)

        return Result(
            newEaseFactor: newEF,
            newIntervalDays: newInterval,
            nextReviewDate: nextDate
        )
    }

    /// Convenience: maps the simple "Got it" / "Again" binary choice
    /// to SM-2 quality ratings.
    ///
    /// - "Got it" → quality **4** (correct with some hesitation)
    ///   Quality 4 rather than 5 ("perfect recall"): a tap-to-flip UI cannot
    ///   distinguish hesitation from effortless recall, so we default to the
    ///   more conservative rating. This prevents EF from drifting toward the
    ///   4.0 upper bound on cards that are "just about" remembered — keeping
    ///   intervals slightly shorter and review quality higher.
    ///
    /// - "Again"  → quality **1** (wrong, but recognised answer)
    ///   Quality 1 rather than 0 ("complete blackout"): after the card flips
    ///   and the correct answer is shown, virtually all users recognise it.
    ///   Using 0 would over-penalise EF for cards that simply need more
    ///   repetitions, compressing intervals toward 1 day permanently.
    static func qualityFromBinary(correct: Bool) -> Int {
        correct ? 4 : 1
    }
}
