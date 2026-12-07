import Testing
import Foundation
@testable import QuizzerAI

// MARK: - SM2 Algorithm Tests
//
// Covers every branch and boundary value of SM2.schedule() and SM2.qualityFromBinary().
// SM-2 is the core scheduling engine — regressions here silently break all
// spaced-repetition behaviour without any visible UI failure.

@Suite("SM2")
struct SM2Tests {

    // MARK: - qualityFromBinary

    @Suite("qualityFromBinary")
    struct QualityFromBinaryTests {

        @Test("correct: true maps to quality 4")
        func correctMapsToFour() {
            #expect(SM2.qualityFromBinary(correct: true) == 4)
        }

        @Test("correct: false maps to quality 1")
        func incorrectMapsToOne() {
            #expect(SM2.qualityFromBinary(correct: false) == 1)
        }
    }

    // MARK: - Quality clamping

    @Suite("Quality clamping")
    struct QualityClampingTests {

        @Test("Negative quality is treated as 0 (complete blackout)")
        func negativeQualityClampedToZero() {
            let result = SM2.schedule(quality: -5, currentEF: 2.5, currentInterval: 10, successfulReviewsBefore: 5)
            // quality 0: interval resets to 1
            #expect(result.newIntervalDays == 1)
        }

        @Test("Quality above 5 is treated as 5 (perfect recall)")
        func qualityAboveFiveClampedToFive() {
            let unclamped = SM2.schedule(quality: 99, currentEF: 2.5, currentInterval: 10, successfulReviewsBefore: 5)
            let clamped   = SM2.schedule(quality: 5,  currentEF: 2.5, currentInterval: 10, successfulReviewsBefore: 5)
            #expect(unclamped.newIntervalDays == clamped.newIntervalDays)
            #expect(abs(unclamped.newEaseFactor - clamped.newEaseFactor) < 0.0001)
        }
    }

    // MARK: - Interval branches

    @Suite("Interval branches")
    struct IntervalBranchTests {

        // Branch 1: quality < 3 → always reset regardless of prior interval
        @Test("quality 0 resets interval to 1 regardless of prior interval")
        func quality0ResetsInterval() {
            let result = SM2.schedule(quality: 0, currentEF: 2.5, currentInterval: 100, successfulReviewsBefore: 10)
            #expect(result.newIntervalDays == 1)
        }

        @Test("quality 1 resets interval to 1 regardless of prior interval")
        func quality1ResetsInterval() {
            let result = SM2.schedule(quality: 1, currentEF: 2.5, currentInterval: 50, successfulReviewsBefore: 7)
            #expect(result.newIntervalDays == 1)
        }

        @Test("quality 2 resets interval to 1 regardless of prior interval")
        func quality2ResetsInterval() {
            let result = SM2.schedule(quality: 2, currentEF: 2.5, currentInterval: 30, successfulReviewsBefore: 4)
            #expect(result.newIntervalDays == 1)
        }

        // Branch 2: quality >= 3 AND reviewCount == 0 → first successful review → 1 day
        @Test("First successful review (reviewCount 0) returns interval 1")
        func firstSuccessfulReviewReturnsOne() {
            let result = SM2.schedule(quality: 3, currentEF: 2.5, currentInterval: 0, successfulReviewsBefore: 0)
            #expect(result.newIntervalDays == 1)
        }

        @Test("Perfect first review (quality 5, reviewCount 0) still returns interval 1")
        func perfectFirstReviewReturnsOne() {
            let result = SM2.schedule(quality: 5, currentEF: 2.5, currentInterval: 0, successfulReviewsBefore: 0)
            #expect(result.newIntervalDays == 1)
        }

        // Branch 3: quality >= 3 AND reviewCount == 1 → second successful review → 6 days
        @Test("Second successful review (reviewCount 1) returns interval 6")
        func secondSuccessfulReviewReturnsSix() {
            let result = SM2.schedule(quality: 4, currentEF: 2.5, currentInterval: 1, successfulReviewsBefore: 1)
            #expect(result.newIntervalDays == 6)
        }

        @Test("Second review with quality 3 still returns interval 6")
        func secondReviewQuality3ReturnsSix() {
            let result = SM2.schedule(quality: 3, currentEF: 2.5, currentInterval: 1, successfulReviewsBefore: 1)
            #expect(result.newIntervalDays == 6)
        }

        // Branch 4: quality >= 3 AND reviewCount >= 2 → interval = currentInterval * newEF
        @Test("Subsequent review interval equals currentInterval × newEaseFactor")
        func subsequentReviewUsesEFMultiplier() {
            let ef: Double = 2.5
            let interval: Double = 6
            let result = SM2.schedule(quality: 4, currentEF: ef, currentInterval: interval, successfulReviewsBefore: 2)
            let expectedEF = max(1.3, ef + (0.1 - (5.0 - 4.0) * (0.08 + (5.0 - 4.0) * 0.02)))
            let expectedInterval = interval * expectedEF
            #expect(abs(result.newIntervalDays - expectedInterval) < 0.001)
        }

        @Test("Quality 3 on a subsequent review uses the updated (lower) EF")
        func quality3SubsequentReviewUsesUpdatedEF() {
            let result = SM2.schedule(quality: 3, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 2)
            // EF' = 2.5 + (0.1 - 2 * (0.08 + 2 * 0.02)) = 2.5 + (0.1 - 0.24) = 2.36
            let expectedEF = max(1.3, 2.5 + 0.1 - (5.0 - 3.0) * (0.08 + (5.0 - 3.0) * 0.02))
            let expectedInterval = 6.0 * expectedEF
            #expect(abs(result.newIntervalDays - expectedInterval) < 0.001)
        }
    }

    // MARK: - Ease factor bounds

    @Suite("Ease factor")
    struct EaseFactorTests {

        @Test("Ease factor never drops below 1.3 regardless of quality 0 repetitions")
        func easeFactorFloorIsOnePointThree() {
            var ef = 2.5
            // Repeatedly apply quality 0 — EF must never go below 1.3
            for _ in 0..<20 {
                let result = SM2.schedule(quality: 0, currentEF: ef, currentInterval: 1, successfulReviewsBefore: 3)
                ef = result.newEaseFactor
                #expect(ef >= 1.3)
            }
            #expect(abs(ef - 1.3) < 0.0001, "EF should converge to and hold at 1.3")
        }

        @Test("Quality 5 increases ease factor above baseline 2.5")
        func quality5IncreasesEaseFactor() {
            let result = SM2.schedule(quality: 5, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 2)
            #expect(result.newEaseFactor > 2.5)
        }

        @Test("Quality 4 keeps ease factor unchanged (delta == 0.0 exactly)")
        func quality4KeepsEFUnchanged() {
            let result = SM2.schedule(quality: 4, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 2)
            // EF' = 2.5 + (0.1 - 1 * (0.08 + 1 * 0.02)) = 2.5 + 0.0 = 2.5
            // quality 4: delta = 0.1 - (5-4) * (0.08 + (5-4) * 0.02) = 0.1 - 0.10 = 0.0
            // EF is neither increased nor decreased — it is a fixed point of the formula.
            #expect(abs(result.newEaseFactor - 2.5) < 0.0001)
        }

        @Test("Quality 3 decreases ease factor")
        func quality3DecreasesEF() {
            let result = SM2.schedule(quality: 3, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 2)
            #expect(result.newEaseFactor < 2.5)
        }

        @Test("Ease factor never exceeds 4.0 regardless of quality 5 repetitions")
        func easeFactorCeilingIsFourPointZero() {
            var ef = 4.0
            // Repeatedly apply quality 5 — EF must never exceed 4.0
            for _ in 0..<20 {
                let result = SM2.schedule(quality: 5, currentEF: ef, currentInterval: 1, successfulReviewsBefore: 3)
                ef = result.newEaseFactor
                #expect(ef <= 4.0)
            }
            #expect(abs(ef - 4.0) < 0.0001, "EF should converge to and hold at 4.0")
        }

        @Test("Starting from EF 2.5 with perfect reviews EF stays at or below 4.0")
        func easeFactorCeilingEnforcedFromBaseline() {
            var ef = 2.5
            // 50 perfect reviews — EF must never break the 4.0 ceiling
            for _ in 0..<50 {
                let result = SM2.schedule(quality: 5, currentEF: ef, currentInterval: 6, successfulReviewsBefore: 3)
                ef = result.newEaseFactor
                #expect(ef <= 4.0)
            }
        }

        // MARK: T1 — Subsequent review at minimum EF (the "card you always fail" path)
        //
        // An existing card with EF 2.5 degrades toward 1.3 after repeated quality-0
        // answers (easeFactorFloorIsOnePointThree proves EF stops there). What wasn't
        // tested is that the subsequent-review branch (reviewCount ≥ 2) still computes
        // a correct interval AT that floor: interval = max(1, currentInterval × 1.3).
        // Without this test a regression that accidentally used the RAW newEF before
        // clamping in the interval multiplier would produce interval < expected.

        @Test("Subsequent review at EF floor (1.3): EF holds and interval grows as interval × 1.3")
        func subsequentReviewAtMinimumEaseFactor() {
            // Quality 3 at EF 1.3:
            //   delta = 0.1 − (5−3) × (0.08 + (5−3) × 0.02) = 0.1 − 2 × 0.12 = −0.14
            //   newEF = max(1.3, 1.3 − 0.14) = max(1.3, 1.16) = 1.3  ← floor applies
            //   interval = max(1, 6.0 × 1.3) = 7.8
            let ef = 1.3
            let interval = 6.0
            let result = SM2.schedule(
                quality: 3,
                currentEF: ef,
                currentInterval: interval,
                successfulReviewsBefore: 2
            )
            #expect(abs(result.newEaseFactor - 1.3) < 0.0001,
                    "EF must stay clamped at 1.3 — delta is negative, floor must hold")
            #expect(abs(result.newIntervalDays - 7.8) < 0.001,
                    "Interval must use floor EF in the multiplier: 6.0 × 1.3 = 7.8")
        }

        @Test("Card always answered quality-1 stays at EF 1.3 forever (floor never broken)")
        func alwaysFailingCardEFNeverBreaksFloor() {
            var ef = 2.5
            var interval = 1.0
            var reviewCount = 2
            for _ in 0..<30 {
                let r = SM2.schedule(
                    quality: 1,
                    currentEF: ef,
                    currentInterval: interval,
                    successfulReviewsBefore: reviewCount
                )
                ef = r.newEaseFactor
                interval = r.newIntervalDays
                reviewCount += 1
                #expect(ef >= 1.3, "EF must never fall below the 1.3 floor regardless of answer quality")
            }
            #expect(abs(ef - 1.3) < 0.0001, "EF should converge to and hold at 1.3 after repeated failures")
        }
    }

    // MARK: - Next review date

    @Suite("Next review date")
    struct NextReviewDateTests {

        @Test("nextReviewDate is approximately interval days from now")
        func nextReviewDateIsIntervalDaysFromNow() {
            let before = Date()
            let result = SM2.schedule(quality: 5, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 2)
            let after = Date()

            let expectedSeconds = result.newIntervalDays * 86400
            let actualSeconds = result.nextReviewDate.timeIntervalSince(before)

            // Allow ±2s tolerance for test execution time
            #expect(actualSeconds >= expectedSeconds - 2)
            #expect(actualSeconds <= expectedSeconds + (after.timeIntervalSince(before)) + 2)
        }

        @Test("Reset card (quality 0) has nextReviewDate approximately 1 day from now")
        func resetCardDueTomorrow() {
            let result = SM2.schedule(quality: 0, currentEF: 2.5, currentInterval: 30, successfulReviewsBefore: 5)
            let oneDaySeconds: TimeInterval = 86400
            let delta = result.nextReviewDate.timeIntervalSinceNow
            #expect(abs(delta - oneDaySeconds) < 5)
        }

        @Test("Second review card has nextReviewDate approximately 6 days from now")
        func secondReviewCardDueInSixDays() {
            let result = SM2.schedule(quality: 4, currentEF: 2.5, currentInterval: 1, successfulReviewsBefore: 1)
            let sixDaysSeconds: TimeInterval = 6 * 86400
            let delta = result.nextReviewDate.timeIntervalSinceNow
            #expect(abs(delta - sixDaysSeconds) < 5)
        }

        // MARK: - Deterministic date injection (reviewedAt:)
        //
        // Passing a fixed `reviewedAt` date makes these tests independent of the system
        // clock — they produce the same result whether run in CI at midnight or on a
        // developer machine mid-afternoon. Compare this with the "approximately N days
        // from now" tests above, which have a ±5s tolerance and can theoretically flake
        // if the test process is suspended between `SM2.schedule()` and the `Date()` call.

        @Test("nextReviewDate is exactly interval days from the injected reviewedAt date")
        func nextReviewDateIsExactFromInjectedDate() {
            // A fixed epoch-style date that's well outside real calendar ambiguity
            let fixedDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
            // quality 4: efDelta = 0.1 - 1*(0.08 + 1*0.02) = 0.0 → EF stays at 2.5
            // successfulReviewsBefore 2 → newInterval = 6 * 2.5 = 15 days
            let result = SM2.schedule(
                quality: 4, currentEF: 2.5, currentInterval: 6,
                successfulReviewsBefore: 2, reviewedAt: fixedDate
            )
            let expectedSeconds = (result.newIntervalDays * 86_400).rounded()
            let actualDelta = result.nextReviewDate.timeIntervalSince(fixedDate)
            // Calendar.date(byAdding:) preserves whole-second precision; allow ≤1 s drift
            #expect(abs(actualDelta - expectedSeconds) <= 1,
                    "nextReviewDate should be exactly \(Int(expectedSeconds)) s after reviewedAt")
        }

        @Test("Reset card (quality 0) nextReviewDate is exactly 1 day from the injected date")
        func resetCardNextDateIsExactlyOneDayFromInjected() {
            let fixedDate = Date(timeIntervalSinceReferenceDate: 500_000)
            let result = SM2.schedule(
                quality: 0, currentEF: 2.5, currentInterval: 30,
                successfulReviewsBefore: 5, reviewedAt: fixedDate
            )
            let oneDaySeconds: TimeInterval = 86_400
            let delta = result.nextReviewDate.timeIntervalSince(fixedDate)
            #expect(abs(delta - oneDaySeconds) <= 1)
        }

        @Test("Second-review card (reviewedAt injected) nextReviewDate is exactly 6 days from injected date")
        func secondReviewNextDateExactFromInjected() {
            let fixedDate = Date(timeIntervalSinceReferenceDate: 750_000)
            let result = SM2.schedule(
                quality: 5, currentEF: 2.5, currentInterval: 1,
                successfulReviewsBefore: 1, reviewedAt: fixedDate
            )
            #expect(result.newIntervalDays == 6)
            let sixDaysSeconds: TimeInterval = 6 * 86_400
            let delta = result.nextReviewDate.timeIntervalSince(fixedDate)
            #expect(abs(delta - sixDaysSeconds) <= 1)
        }
    }

    // MARK: - SM-2 spec compliance

    @Suite("SM-2 spec compliance")
    struct SpecComplianceTests {

        @Test("Full sequence: new card reviewed 3 times with quality 5 produces growing intervals")
        func growingIntervalsOnPerfectReview() {
            // Review 1: reviewCount=0, interval=0 → interval 1
            let r1 = SM2.schedule(quality: 5, currentEF: 2.5, currentInterval: 0, successfulReviewsBefore: 0)
            #expect(r1.newIntervalDays == 1)

            // Review 2: reviewCount=1, interval=1 → interval 6
            let r2 = SM2.schedule(quality: 5, currentEF: r1.newEaseFactor, currentInterval: r1.newIntervalDays, successfulReviewsBefore: 1)
            #expect(r2.newIntervalDays == 6)

            // Review 3: reviewCount=2 → interval = 6 * EF (should be > 6)
            let r3 = SM2.schedule(quality: 5, currentEF: r2.newEaseFactor, currentInterval: r2.newIntervalDays, successfulReviewsBefore: 2)
            #expect(r3.newIntervalDays > 6)

            // Each interval must be longer than the previous
            #expect(r2.newIntervalDays > r1.newIntervalDays)
            #expect(r3.newIntervalDays > r2.newIntervalDays)
        }

        @Test("Failed review (quality 1) after long interval resets to day 1")
        func failedReviewAfterLongIntervalResets() {
            let result = SM2.schedule(quality: 1, currentEF: 2.8, currentInterval: 60, successfulReviewsBefore: 10)
            #expect(result.newIntervalDays == 1)
        }

        @Test("Boundary quality 3 is treated as passing (does not reset interval)")
        func quality3IsPassing() {
            // reviewCount=1 → interval should be 6, not 1 (reset)
            let result = SM2.schedule(quality: 3, currentEF: 2.5, currentInterval: 1, successfulReviewsBefore: 1)
            #expect(result.newIntervalDays == 6)
        }

        @Test("Boundary quality 2 is treated as failing (resets interval)")
        func quality2IsFailing() {
            let result = SM2.schedule(quality: 2, currentEF: 2.5, currentInterval: 6, successfulReviewsBefore: 1)
            #expect(result.newIntervalDays == 1)
        }
    }

    // MARK: - Zero-interval trap regression (T-9)
    //
    // If intervalDays is 0 and reviewCount >= 2 (e.g. from a migration or unexpected
    // code path), the "subsequent" tier computes 0 * EF = 0. Without the max(1,...) floor
    // added to SM2.schedule, nextReviewDate would equal Date() and the card would be
    // permanently "due now" with no way to escape — every successful review produces
    // the same zero interval. This suite guards that regression.

    @Suite("Zero-interval trap (T-9 regression guard)")
    struct ZeroIntervalTrapTests {

        @Test("currentInterval=0 with reviewCount=2 returns at least 1 day (not stuck at 0)")
        func zeroIntervalSubsequentReviewReturnsAtLeastOne() {
            let result = SM2.schedule(quality: 4, currentEF: 2.5, currentInterval: 0, successfulReviewsBefore: 2)
            #expect(result.newIntervalDays >= 1,
                    "Zero currentInterval must produce at least 1-day interval to escape the due-forever trap")
        }

        @Test("currentInterval=0 with reviewCount=10 returns at least 1 day")
        func zeroIntervalHighReviewCountReturnsAtLeastOne() {
            let result = SM2.schedule(quality: 5, currentEF: 2.6, currentInterval: 0, successfulReviewsBefore: 10)
            #expect(result.newIntervalDays >= 1)
        }

        @Test("nextReviewDate is in the future when currentInterval=0 and reviewCount>=2")
        func zeroIntervalNextDateIsInFuture() {
            let result = SM2.schedule(quality: 4, currentEF: 2.5, currentInterval: 0, successfulReviewsBefore: 3)
            #expect(result.nextReviewDate > Date())
        }

        @Test("Repeated reviews from currentInterval=0 produce growing intervals (not stuck)")
        func repeatedReviewsFromZeroGrowCorrectly() {
            // Simulate a card that somehow ended up with intervalDays=0
            var interval = 0.0
            var ef = 2.5
            var reviewCount = 2

            for _ in 0..<3 {
                let r = SM2.schedule(quality: 4, currentEF: ef, currentInterval: interval, successfulReviewsBefore: reviewCount)
                #expect(r.newIntervalDays >= 1)
                interval    = r.newIntervalDays
                ef          = r.newEaseFactor
                reviewCount += 1
            }
            // After 3 reviews from zero, interval must be growing
            #expect(interval > 1)
        }
    }
}
