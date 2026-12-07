import Testing
import Foundation
@testable import QuizzerAI

// MARK: - StudyClass unit tests
//
// All tests use freshly-created @Model instances without a ModelContext.
// SwiftData @Model objects are fully usable in-memory without persistence.

@Suite("StudyClass")
struct StudyClassTests {

    // MARK: - Initialisation

    @Test("Name is stored correctly")
    func nameStored() {
        let sc = StudyClass(name: "Physics")
        #expect(sc.name == "Physics")
    }

    @Test("Subject is stored correctly when provided")
    func subjectStored() {
        let sc = StudyClass(name: "Physics", subject: "Science")
        #expect(sc.subject == "Science")
    }

    @Test("Default subject is empty string")
    func defaultSubjectIsEmpty() {
        let sc = StudyClass(name: "Maths")
        #expect(sc.subject == "")
    }

    @Test("Default colorHex is ocean teal")
    func defaultColorHexIsOceanTeal() {
        let sc = StudyClass(name: "Biology")
        #expect(sc.colorHex == "#14B8A6")
    }

    @Test("Custom colorHex is stored correctly")
    func customColorHexStored() {
        let sc = StudyClass(name: "Chemistry", colorHex: "#10B981")
        #expect(sc.colorHex == "#10B981")
    }

    @Test("Decks list is empty by default")
    func decksEmptyByDefault() {
        let sc = StudyClass(name: "History")
        #expect(sc.decks.isEmpty)
    }

    @Test("Each init produces a distinct UUID")
    func uniqueIDs() {
        let a = StudyClass(name: "A")
        let b = StudyClass(name: "B")
        #expect(a.id != b.id)
    }

    @Test("createdAt is set at construction time")
    func createdAtIsSet() {
        let before = Date()
        let sc = StudyClass(name: "Test")
        let after = Date()
        #expect(sc.createdAt >= before)
        #expect(sc.createdAt <= after)
    }

    // MARK: - totalCount

    @Test("totalCount is 0 for class with no decks")
    func totalCountEmptyClass() {
        let sc = StudyClass(name: "Test")
        #expect(sc.totalCount == 0)
    }

    @Test("totalCount is 0 for class with decks but no flashcards")
    func totalCountDecksWithNoCards() {
        let sc = StudyClass(name: "Test")
        sc.decks = [Deck(title: "Ch1"), Deck(title: "Ch2")]
        #expect(sc.totalCount == 0)
    }

    @Test("totalCount sums all flashcards regardless of state")
    func totalCountSumsAllStates() {
        let sc = StudyClass(name: "Test")
        let deck = Deck(title: "Ch")
        let pending = Flashcard(); pending.state = .pending
        let active  = Flashcard(); active.state  = .active
        let failed  = Flashcard(); failed.state  = .failed
        deck.flashcards = [pending, active, failed]
        sc.decks = [deck]
        #expect(sc.totalCount == 3)
    }

    @Test("totalCount sums across multiple decks")
    func totalCountAcrossMultipleDecks() {
        let sc = StudyClass(name: "Test")

        let deck1 = Deck(title: "Ch1")
        deck1.flashcards = [Flashcard(), Flashcard(), Flashcard()]

        let deck2 = Deck(title: "Ch2")
        deck2.flashcards = [Flashcard(), Flashcard()]

        sc.decks = [deck1, deck2]
        #expect(sc.totalCount == 5)
    }

    @Test("totalCount with mixed-population decks")
    func totalCountMixedDecks() {
        let sc = StudyClass(name: "Test")

        let deck1 = Deck(title: "Ch1")
        deck1.flashcards = [Flashcard()]

        let emptyDeck = Deck(title: "Ch2")
        // no flashcards

        let deck3 = Deck(title: "Ch3")
        deck3.flashcards = [Flashcard(), Flashcard()]

        sc.decks = [deck1, emptyDeck, deck3]
        #expect(sc.totalCount == 3)
    }

    // MARK: - pendingCount

    @Test("pendingCount is 0 for class with no decks")
    func pendingCountEmptyClass() {
        let sc = StudyClass(name: "Test")
        #expect(sc.pendingCount == 0)
    }

    @Test("pendingCount is 0 when all cards are active")
    func pendingCountZeroWhenAllActive() {
        let sc = StudyClass(name: "Test")
        let deck = Deck(title: "Ch")
        let a1 = Flashcard(); a1.state = .active
        let a2 = Flashcard(); a2.state = .active
        deck.flashcards = [a1, a2]
        sc.decks = [deck]
        #expect(sc.pendingCount == 0)
    }

    @Test("pendingCount only counts pending-state cards")
    func pendingCountFiltersCorrectly() {
        let sc = StudyClass(name: "Test")
        let deck = Deck(title: "Ch")
        let p = Flashcard(); p.state = .pending
        let a = Flashcard(); a.state = .active
        let f = Flashcard(); f.state = .failed
        deck.flashcards = [p, a, f]
        sc.decks = [deck]
        #expect(sc.pendingCount == 1)
    }

    @Test("pendingCount sums pending cards across multiple decks")
    func pendingCountAcrossDecks() {
        let sc = StudyClass(name: "Test")

        let deck1 = Deck(title: "Ch1")
        let p1 = Flashcard(); p1.state = .pending
        let a1 = Flashcard(); a1.state = .active
        deck1.flashcards = [p1, a1]

        let deck2 = Deck(title: "Ch2")
        let p2 = Flashcard(); p2.state = .pending
        let p3 = Flashcard(); p3.state = .pending
        let f1 = Flashcard(); f1.state = .failed
        deck2.flashcards = [p2, p3, f1]

        sc.decks = [deck1, deck2]
        #expect(sc.pendingCount == 3)
    }

    @Test("pendingCount is 0 when all cards are failed")
    func pendingCountZeroWhenAllFailed() {
        let sc = StudyClass(name: "Test")
        let deck = Deck(title: "Ch")
        let f1 = Flashcard(); f1.state = .failed
        let f2 = Flashcard(); f2.state = .failed
        deck.flashcards = [f1, f2]
        sc.decks = [deck]
        #expect(sc.pendingCount == 0)
    }

    // MARK: - totalCount vs pendingCount consistency

    @Test("totalCount is always >= pendingCount")
    func totalCountAtLeastPending() {
        let sc = StudyClass(name: "Test")
        let deck = Deck(title: "Ch")
        let p = Flashcard(); p.state = .pending
        let a = Flashcard(); a.state = .active
        deck.flashcards = [p, a]
        sc.decks = [deck]
        #expect(sc.totalCount >= sc.pendingCount)
    }
}
