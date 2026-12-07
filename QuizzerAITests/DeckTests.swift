import Testing
import Foundation
@testable import QuizzerAI

@Suite("Deck")
struct DeckTests {

    // MARK: - Initialisation

    @Test("Title is stored correctly")
    func titleStored() {
        let deck = Deck(title: "Biology")
        #expect(deck.title == "Biology")
    }

    @Test("lastStudiedAt is nil by default")
    func lastStudiedAtNilByDefault() {
        let deck = Deck(title: "Test")
        #expect(deck.lastStudiedAt == nil)
    }

    @Test("flashcards is empty by default")
    func flashcardsEmptyByDefault() {
        let deck = Deck(title: "Test")
        #expect(deck.flashcards.isEmpty)
    }

    // MARK: - pendingFlashcards

    @Test("pendingFlashcards returns only pending cards")
    func pendingFlashcardsFilter() {
        let deck = Deck(title: "Test")
        let pending = Flashcard(); pending.state = .pending
        let active  = Flashcard(); active.state  = .active
        let failed  = Flashcard(); failed.state  = .failed
        deck.flashcards = [pending, active, failed]

        #expect(deck.pendingFlashcards.count == 1)
        #expect(deck.pendingFlashcards.first?.state == .pending)
    }

    @Test("pendingFlashcards is empty when all cards are active")
    func pendingFlashcardsEmptyWhenAllActive() {
        let deck = Deck(title: "Test")
        let a = Flashcard(); a.state = .active
        let b = Flashcard(); b.state = .active
        deck.flashcards = [a, b]
        #expect(deck.pendingFlashcards.isEmpty)
    }

    // MARK: - activeFlashcards

    @Test("activeFlashcards returns only active cards")
    func activeFlashcardsFilter() {
        let deck = Deck(title: "Test")
        let pending = Flashcard(); pending.state = .pending
        let active  = Flashcard(); active.state  = .active
        deck.flashcards = [pending, active]

        #expect(deck.activeFlashcards.count == 1)
        #expect(deck.activeFlashcards.first?.state == .active)
    }

    // MARK: - progressFraction

    @Test("progressFraction is 0 when no flashcards")
    func progressFractionEmptyDeck() {
        let deck = Deck(title: "Test")
        #expect(deck.progressFraction == 0.0)
    }

    @Test("progressFraction is 1.0 when all cards active")
    func progressFractionAllActive() {
        let deck = Deck(title: "Test")
        let a = Flashcard(); a.state = .active
        let b = Flashcard(); b.state = .active
        deck.flashcards = [a, b]
        #expect(deck.progressFraction == 1.0)
    }

    @Test("progressFraction is 0.5 for half active")
    func progressFractionHalf() {
        let deck = Deck(title: "Test")
        let active  = Flashcard(); active.state  = .active
        let pending = Flashcard(); pending.state = .pending
        deck.flashcards = [active, pending]
        #expect(deck.progressFraction == 0.5)
    }

    @Test("progressFraction is 0 when all cards pending")
    func progressFractionAllPending() {
        let deck = Deck(title: "Test")
        let a = Flashcard(); a.state = .pending
        let b = Flashcard(); b.state = .pending
        deck.flashcards = [a, b]
        #expect(deck.progressFraction == 0.0)
    }
}

// MARK: - Deck sort order

@Suite("Deck sort order")
struct DeckSortOrderTests {

    @Test("pendingFlashcards are sorted oldest-capturedAt first")
    func pendingFlashcardsSortedOldestFirst() {
        let deck = Deck(title: "Test")

        let old    = Flashcard(); old.state    = .pending
        let recent = Flashcard(); recent.state = .pending
        old.capturedAt    = Date(timeIntervalSince1970: 100)
        recent.capturedAt = Date(timeIntervalSince1970: 200)

        // Insert newest first to confirm sort is applied, not insertion order.
        deck.flashcards = [recent, old]

        let sorted = deck.pendingFlashcards
        #expect(sorted.count == 2)
        #expect(sorted[0].capturedAt < sorted[1].capturedAt)
        #expect(sorted[0].capturedAt == old.capturedAt)
    }

    @Test("activeFlashcards are sorted oldest-capturedAt first")
    func activeFlashcardsSortedOldestFirst() {
        let deck = Deck(title: "Test")

        let old    = Flashcard(); old.state    = .active
        let middle = Flashcard(); middle.state = .active
        let recent = Flashcard(); recent.state = .active
        old.capturedAt    = Date(timeIntervalSince1970: 100)
        middle.capturedAt = Date(timeIntervalSince1970: 150)
        recent.capturedAt = Date(timeIntervalSince1970: 200)

        // Insert in shuffled order.
        deck.flashcards = [recent, old, middle]

        let sorted = deck.activeFlashcards
        #expect(sorted.count == 3)
        #expect(sorted[0].capturedAt == old.capturedAt)
        #expect(sorted[1].capturedAt == middle.capturedAt)
        #expect(sorted[2].capturedAt == recent.capturedAt)
    }

    @Test("pendingCount and activeCount are consistent with filtered array counts")
    func countPropertiesMatchFilteredArrayCount() {
        let deck = Deck(title: "Test")
        let p1 = Flashcard(); p1.state = .pending
        let p2 = Flashcard(); p2.state = .pending
        let a1 = Flashcard(); a1.state = .active
        deck.flashcards = [p1, p2, a1]

        #expect(deck.pendingCount == deck.pendingFlashcards.count)
        #expect(deck.activeCount  == deck.activeFlashcards.count)
    }

    @Test("pendingCount + activeCount never exceeds total flashcard count")
    func countsDoNotExceedTotal() {
        let deck = Deck(title: "Test")
        let p = Flashcard(); p.state = .pending
        let a = Flashcard(); a.state = .active
        let f = Flashcard(); f.state = .failed
        deck.flashcards = [p, a, f]

        #expect(deck.pendingCount + deck.activeCount <= deck.flashcards.count)
    }
}

// MARK: - isDue / dueFlashcards / dueCount (T-1 regression guard)
//
// isDue is the gating predicate for spaced-repetition scheduling. Bugs here let
// pending/failed cards enter a cram session with nil question/answer, corrupting
// reviewCount and producing blank SM-2 scheduling entries.

@Suite("Flashcard.isDue")
struct FlashcardIsDueTests {

    // MARK: - Non-active states are never due

    @Test("Pending card is never due regardless of nextReviewDate")
    func pendingCardIsNeverDue() {
        let card = Flashcard()
        card.state = .pending
        card.nextReviewDate = nil
        #expect(card.isDue == false)
    }

    @Test("Failed card is never due regardless of nextReviewDate")
    func failedCardIsNeverDue() {
        let card = Flashcard()
        card.state = .failed
        card.nextReviewDate = Date().addingTimeInterval(-86400) // past
        #expect(card.isDue == false)
    }

    @Test("Pending card with past nextReviewDate is still not due")
    func pendingCardWithPastDateIsNotDue() {
        let card = Flashcard()
        card.state = .pending
        card.nextReviewDate = Date(timeIntervalSince1970: 0) // epoch
        #expect(card.isDue == false)
    }

    // MARK: - Active with no scheduled date

    @Test("Active card with nil nextReviewDate is due (never scheduled)")
    func activeWithNoScheduleIsDue() {
        let card = Flashcard()
        card.state = .active
        card.nextReviewDate = nil
        #expect(card.isDue == true)
    }

    // MARK: - Active with past date

    @Test("Active card with nextReviewDate in the past is due")
    func activeWithPastDateIsDue() {
        let card = Flashcard()
        card.state = .active
        card.nextReviewDate = Date().addingTimeInterval(-1) // 1 second ago
        #expect(card.isDue == true)
    }

    @Test("Active card with nextReviewDate exactly at epoch is due")
    func activeWithEpochDateIsDue() {
        let card = Flashcard()
        card.state = .active
        card.nextReviewDate = Date(timeIntervalSince1970: 0)
        #expect(card.isDue == true)
    }

    // MARK: - Active with future date

    @Test("Active card with nextReviewDate far in the future is not due")
    func activeWithFutureDateIsNotDue() {
        let card = Flashcard()
        card.state = .active
        card.nextReviewDate = Date().addingTimeInterval(86400) // tomorrow
        #expect(card.isDue == false)
    }
}

@Suite("Deck.dueFlashcards / dueCount")
struct DeckDueTests {

    @Test("dueFlashcards excludes pending and failed cards")
    func dueFlashcardsExcludesNonActive() {
        let deck = Deck(title: "Test")
        let pending = Flashcard(); pending.state = .pending
        let failed  = Flashcard(); failed.state  = .failed
        let active  = Flashcard(); active.state  = .active; active.nextReviewDate = nil
        deck.flashcards = [pending, failed, active]

        let due = deck.dueFlashcards
        #expect(due.count == 1)
        #expect(due.first?.state == .active)
    }

    @Test("dueFlashcards is empty when no active cards exist")
    func dueFlashcardsEmptyWithNoPendingOrActive() {
        let deck = Deck(title: "Test")
        let f = Flashcard(); f.state = .failed
        deck.flashcards = [f]
        #expect(deck.dueFlashcards.isEmpty)
    }

    @Test("dueFlashcards includes active cards with nil nextReviewDate")
    func dueFlashcardsIncludesUnscheduled() {
        let deck = Deck(title: "Test")
        let a = Flashcard(); a.state = .active; a.nextReviewDate = nil
        deck.flashcards = [a]
        #expect(deck.dueFlashcards.count == 1)
    }

    @Test("dueFlashcards excludes active cards with future nextReviewDate")
    func dueFlashcardsExcludesFutureCards() {
        let deck = Deck(title: "Test")
        let future = Flashcard()
        future.state = .active
        future.nextReviewDate = Date().addingTimeInterval(86400)
        deck.flashcards = [future]
        #expect(deck.dueFlashcards.isEmpty)
    }

    @Test("dueFlashcards includes cards past their nextReviewDate")
    func dueFlashcardsIncludesPastCards() {
        let deck = Deck(title: "Test")
        let overdue = Flashcard()
        overdue.state = .active
        overdue.nextReviewDate = Date().addingTimeInterval(-3600) // 1 hour ago
        deck.flashcards = [overdue]
        #expect(deck.dueFlashcards.count == 1)
    }

    @Test("dueCount matches dueFlashcards.count")
    func dueCountMatchesArrayCount() {
        let deck = Deck(title: "Test")
        let due1 = Flashcard(); due1.state = .active; due1.nextReviewDate = nil
        let due2 = Flashcard(); due2.state = .active
        due2.nextReviewDate = Date().addingTimeInterval(-1)
        let notDue = Flashcard(); notDue.state = .active
        notDue.nextReviewDate = Date().addingTimeInterval(86400)
        deck.flashcards = [due1, due2, notDue]

        #expect(deck.dueCount == deck.dueFlashcards.count)
        #expect(deck.dueCount == 2)
    }

    @Test("dueCount is 0 for an empty deck")
    func dueCountZeroForEmptyDeck() {
        let deck = Deck(title: "Test")
        #expect(deck.dueCount == 0)
    }

    @Test("dueFlashcards sorted oldest-capturedAt first")
    func dueFlashcardsSortedByDate() {
        let deck = Deck(title: "Test")
        let old    = Flashcard(); old.state    = .active; old.nextReviewDate    = nil
        let recent = Flashcard(); recent.state = .active; recent.nextReviewDate = nil
        old.capturedAt    = Date(timeIntervalSince1970: 100)
        recent.capturedAt = Date(timeIntervalSince1970: 200)
        deck.flashcards = [recent, old]

        let sorted = deck.dueFlashcards
        #expect(sorted.count == 2)
        #expect(sorted[0].capturedAt < sorted[1].capturedAt)
    }
}
