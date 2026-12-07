import Foundation
import Testing
@testable import QuizzerAI

@Suite("Quiz Generator & SM-2 Mastery Stats")
struct QuizAndMasteryTests {

    private func makeActiveCard(question: String, answer: String, reviewCount: Int = 0) -> Flashcard {
        let c = Flashcard()
        c.state = .active
        c.question = question
        c.answer = answer
        c.reviewCount = reviewCount
        return c
    }

    // MARK: - QuizGenerator

    @Test("QuizGenerator returns empty array when fewer than 2 distinct answers exist")
    func requiresAtLeastTwoDistinctAnswers() {
        let single = [makeActiveCard(question: "Q1", answer: "A1")]
        #expect(QuizGenerator.generate(from: single).isEmpty)

        let duplicateAnswers = [
            makeActiveCard(question: "Q1", answer: "Same"),
            makeActiveCard(question: "Q2", answer: "same")
        ]
        #expect(QuizGenerator.generate(from: duplicateAnswers).isEmpty)
    }

    @Test("QuizGenerator produces up to 4 unique choices with exactly 1 correct option per question")
    func generatesFourUniqueOptionsPerQuestion() {
        let cards = [
            makeActiveCard(question: "Capital of France?", answer: "Paris"),
            makeActiveCard(question: "Capital of Turkey?", answer: "Ankara"),
            makeActiveCard(question: "Capital of Spain?", answer: "Madrid"),
            makeActiveCard(question: "Capital of Germany?", answer: "Berlin"),
            makeActiveCard(question: "Capital of Italy?", answer: "Rome")
        ]

        let questions = QuizGenerator.generate(from: cards, maxOptions: 4)
        #expect(questions.count == 5)

        for q in questions {
            #expect(q.options.count == 4)
            #expect(q.options.filter(\.isCorrect).count == 1)
            let uniqueTexts = Set(q.options.map { $0.text.lowercased() })
            #expect(uniqueTexts.count == 4)
            #expect(q.options.contains { $0.isCorrect && $0.text == q.correctAnswer })
        }
    }

    @Test("QuizGenerator ignores pending and failed cards")
    func ignoresNonActiveCards() {
        let pending = Flashcard()
        pending.state = .pending
        pending.question = "Pending Q"
        pending.answer = "Pending A"

        let active1 = makeActiveCard(question: "Q1", answer: "A1")
        let active2 = makeActiveCard(question: "Q2", answer: "A2")

        let questions = QuizGenerator.generate(from: [pending, active1, active2])
        #expect(questions.count == 2)
        #expect(questions.allSatisfy { $0.options.count == 2 })
    }

    // MARK: - DeckMasteryStats

    @Test("Deck.masteryStats partitions active cards into new, learning, and mastered")
    func masteryStatsCalculation() {
        let deck = Deck(title: "Biology")
        let cNew = makeActiveCard(question: "Q1", answer: "A1", reviewCount: 0)
        let cLearning = makeActiveCard(question: "Q2", answer: "A2", reviewCount: 1)
        let cMastered1 = makeActiveCard(question: "Q3", answer: "A3", reviewCount: 2)
        let cMastered2 = makeActiveCard(question: "Q4", answer: "A4", reviewCount: 5)
        let cPending = Flashcard()
        cPending.state = .pending

        deck.flashcards = [cNew, cLearning, cMastered1, cMastered2, cPending]

        let stats = deck.masteryStats
        #expect(stats.activeTotal == 4)
        #expect(stats.newCount == 1)
        #expect(stats.learningCount == 1)
        #expect(stats.masteredCount == 2)
        #expect(stats.masteredPercent == 50)
    }

    @Test("Empty deck reports zero mastery cleanly without division by zero")
    func emptyDeckMastery() {
        let deck = Deck(title: "Empty")
        let stats = deck.masteryStats
        #expect(stats.activeTotal == 0)
        #expect(stats.masteredPercent == 0)
        #expect(stats.masteredFraction == 0)
    }
}
