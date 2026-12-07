import Foundation
import SwiftData

@Model
final class Deck {
    #Index<Deck>([\.createdAt])

    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var lastStudiedAt: Date?

    // Back-reference to the owning StudyClass. The authoritative @Relationship
    // (deleteRule + inverse keypath) lives on StudyClass.decks — annotating only
    // ONE side avoids circular schema references.
    var studyClass: StudyClass?

    @Relationship(deleteRule: .cascade, inverse: \Flashcard.deck)
    var flashcards: [Flashcard] = []

    init(title: String) {
        self.id = UUID()
        self.title = title
        self.createdAt = Date.now
    }

    /// Pending cards sorted by capture date. Use `pendingCount` when you only need the count.
    var pendingFlashcards: [Flashcard] {
        flashcards
            .filter { $0.state == .pending }
            .sorted { $0.capturedAt < $1.capturedAt }
    }

    /// Active cards sorted by capture date. Use `activeCount` when you only need the count.
    var activeFlashcards: [Flashcard] {
        flashcards
            .filter { $0.state == .active }
            .sorted { $0.capturedAt < $1.capturedAt }
    }

    /// O(n) single-pass counts for all three buckets simultaneously.
    ///
    /// Prefer this over calling `pendingCount` and `activeCount` separately when
    /// you need both values at the same render site — each separate property is its
    /// own O(n) pass, so reading both costs O(2n). Use `flashcardCounts` for O(n).
    ///
    ///     let counts = deck.flashcardCounts
    ///     // counts.pending, counts.active, counts.total
    var flashcardCounts: (pending: Int, active: Int, total: Int) {
        var pending = 0
        var active  = 0
        for card in flashcards {
            switch card.state {
            case .pending: pending += 1
            case .active:  active  += 1
            default: break
            }
        }
        return (pending, active, flashcards.count)
    }

    /// O(n) filter without sort — use for display counts and badges.
    var pendingCount: Int { flashcards.count(where: { $0.state == .pending }) }
    var activeCount: Int  { flashcards.count(where: { $0.state == .active  }) }

    /// Active-card fraction for progress indicators.
    ///
    /// ⚠️ CALL-SITE NOTE: this property calls `activeCount` (one O(n) pass) and
    /// reads `flashcards.count` (O(1)). If the same render site also needs
    /// `pendingCount` or `activeCount` separately, use `flashcardCounts` instead —
    /// it returns all three values in a single O(n) pass.
    var progressFraction: Double {
        guard !flashcards.isEmpty else { return 0 }
        return Double(activeCount) / Double(flashcards.count)
    }

    /// Cards due for spaced repetition review (active + past nextReviewDate or never scheduled).
    var dueFlashcards: [Flashcard] {
        flashcards
            .filter { $0.isDue }
            .sorted { $0.capturedAt < $1.capturedAt }
    }

    var dueCount: Int { flashcards.count(where: { $0.isDue }) }
}
