import Foundation

// MARK: - ReviewService
//
// Pure domain service: applies SM-2 scheduling and streak accounting for a single
// flashcard review. Extracted from `CramModeView.recordAnswer()`, which previously
// mixed model mutations, Pro-tier branching, streak calls, batch saves, and SwiftUI
// animation in one 90-line method.
//
// Responsibilities of this service:
//   • Card stat updates     (reviewCount, correctCount, lastReviewedAt)
//   • Deck timestamp update (lastStudiedAt)
//   • SM-2 scheduling       (Pro: full adaptive; Free: faithful tracking with 1-day display)
//   • Streak recording      (streakManager.recordReview)
//
// Responsibilities of the caller (CramModeView):
//   • View score counter    (correctCount += 1)
//   • Batch save            (modelContext.save every 5 answers)
//   • SwiftUI animation     (withAnimation, advanceTask)
//
// `@MainActor` — Flashcard is a SwiftData @Model type whose properties may only be
// read and written on the main actor. StudyStreakManager is also @MainActor-isolated.
// Marking the service @MainActor makes the isolation explicit and lets the compiler
// verify call sites rather than relying on the implicit "SwiftUI view body runs on
// the main thread" rule.

@MainActor
enum ReviewService {

    /// Applies SM-2 scheduling and records the streak for a single card answer.
    ///
    /// - Parameters:
    ///   - correct:        `true` if the user recalled the answer successfully.
    ///   - card:           The flashcard being reviewed. Mutated in-place.
    ///   - deck:           The deck the card belongs to. `lastStudiedAt` is updated.
    ///   - isPro:          Whether the user has a Pro entitlement.
    ///                     Pro: full SM-2 (adaptive EF + interval).
    ///                     Free: SM-2 state tracked faithfully on correct answers,
    ///                     nextReviewDate pinned to tomorrow so upgrade inherits
    ///                     correct intervals without per-session Pro interruption.
    ///   - streakManager:  Receives `recordReview()` after every answered card.
    ///
    /// **Does NOT call `modelContext.save()`** — the caller is responsible for
    /// batching saves to reduce SwiftData `@Query` invalidation overhead. See
    /// `CramModeView.recordAnswer()` for the batch-5 flush pattern.
    static func record(
        correct: Bool,
        for card: Flashcard,
        deck: Deck,
        isPro: Bool,
        streakManager: StudyStreakManager
    ) {
        // Only count successful retrievals toward reviewCount. SM2.schedule uses
        // `successfulReviewsBefore` to select the interval tier:
        //   0 → first correct → 1 day
        //   1 → second correct → 6 days
        //   ≥2 → subsequent → currentInterval × EF
        //
        // Incrementing on failed reviews inflates the tier index: a card failed
        // twice before its first correct answer would receive "subsequent" scheduling
        // instead of "first correct → 1 day", permanently skipping the 6-day step.
        let priorReviewCount = card.reviewCount
        if correct {
            card.reviewCount  += 1
            card.correctCount += 1
        } else {
            // SM-2 requires reviewCount reset to 0 on failed recall so the card
            // restarts the 1 → 6 → (interval × EF) ramp from the beginning.
            // Without this reset, a card failed after N correct reviews would skip
            // straight to the "subsequent" tier on its next correct answer, permanently
            // bypassing the graduated-interval warmup phase.
            //
            // correctCount is reset alongside reviewCount: the SM-2 spec treats a
            // wrong answer as a full state reset, so keeping correctCount > 0 while
            // reviewCount == 0 would produce accuracyRate > 1.0 and corrupt historical
            // accuracy stats for every future correct review on this card.
            card.reviewCount  = 0
            card.correctCount = 0
        }
        card.lastReviewedAt = Date.now
        deck.lastStudiedAt  = Date.now

        // MARK: Spaced-repetition scheduling

        if isPro {
            // Full SM-2: EF and interval both adapt after every review.
            let quality = SM2.qualityFromBinary(correct: correct)
            let result  = SM2.schedule(
                quality: quality,
                currentEF: card.easeFactor,
                currentInterval: card.intervalDays,
                successfulReviewsBefore: priorReviewCount
            )
            card.easeFactor    = result.newEaseFactor
            card.intervalDays  = result.newIntervalDays
            card.nextReviewDate = result.nextReviewDate

        } else {
            // Free tier: fixed 1-day *display* schedule, but SM-2 state is tracked
            // faithfully for correct answers so a Pro upgrade inherits correct intervals.
            //
            // WHY intervalDays must not be forced to 1:
            //   SM2.schedule(priorReviewCount >= 2) computes `currentInterval × EF`.
            //   If intervalDays is always 1, every third+ Pro review returns ~2.5 days
            //   instead of the correct 6 → 15 → 39-day graduation. Storing the true
            //   SM-2 newIntervalDays (1 → 6 → currentInterval × EF) preserves the ramp
            //   so the first Pro session continues exactly where free study left off.
            //
            // WHY EF and intervalDays are only updated on correct answers:
            //   Applying the SM-2 wrong-answer penalty (EF -= 0.2, interval → 1) on
            //   free-tier failures would corrupt difficulty data for cards the user
            //   never had a chance to study with full scheduling. Wrong answers leave
            //   both fields unchanged — the card returns tomorrow regardless.
            if correct {
                let quality  = SM2.qualityFromBinary(correct: true)
                let efResult = SM2.schedule(
                    quality: quality,
                    currentEF: card.easeFactor,
                    currentInterval: card.intervalDays,
                    successfulReviewsBefore: priorReviewCount
                )
                card.easeFactor   = efResult.newEaseFactor
                // Store the true SM-2 interval (not 1) so Pro scheduling starts from
                // the correct accumulated state after upgrade.
                card.intervalDays = efResult.newIntervalDays
            }
            // nextReviewDate is always tomorrow for free tier — regardless of the
            // SM-2 interval stored above. This is the ONLY free-tier scheduling
            // override; intervalDays is left alone to preserve SM-2 fidelity.
            card.nextReviewDate = Calendar.current.date(byAdding: .day, value: 1, to: Date.now)
        }

        // Record streak + daily review count.
        streakManager.recordReview()
    }
}
