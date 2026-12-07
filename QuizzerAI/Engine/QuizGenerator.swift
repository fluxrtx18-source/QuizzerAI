import Foundation

/// A single answer choice in a zero-AI multiple-choice quiz question.
struct QuizOption: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let isCorrect: Bool

    init(id: UUID = UUID(), text: String, isCorrect: Bool) {
        self.id = id
        self.text = text
        self.isCorrect = isCorrect
    }
}

/// A generated multiple-choice question built purely from existing flashcards in a deck.
struct QuizQuestion: Identifiable, Equatable, Sendable {
    let id: UUID
    let cardID: UUID
    let question: String
    let correctAnswer: String
    let explanation: String?
    let options: [QuizOption]
}

/// Generates instant, zero-AI-cost multiple-choice quizzes by pairing each card's
/// answer with unique distractors drawn from sibling cards in the same deck.
enum QuizGenerator {

    /// Builds a shuffled list of multiple-choice questions from `cards`.
    /// Returns an empty array when fewer than 2 cards have distinct non-empty answers.
    static func generate(from cards: [Flashcard], maxOptions: Int = 4) -> [QuizQuestion] {
        let valid: [(card: Flashcard, question: String, answer: String)] = cards.compactMap { card in
            guard card.state == .active,
                  let q = card.question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty,
                  let a = card.answer?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty
            else { return nil }
            return (card, q, a)
        }

        // Collect all unique normalized answers across the deck for distractor sampling.
        var uniqueAnswers: [String] = []
        var seenNormalized: Set<String> = []
        for entry in valid {
            let key = entry.answer.lowercased()
            if seenNormalized.insert(key).inserted {
                uniqueAnswers.append(entry.answer)
            }
        }

        // Need at least 2 distinct answers to form a meaningful multiple-choice question.
        guard uniqueAnswers.count >= 2 else { return [] }

        let targetCount = max(2, min(maxOptions, uniqueAnswers.count))

        return valid.shuffled().map { entry in
            let correctKey = entry.answer.lowercased()
            let distractorPool = uniqueAnswers.filter { $0.lowercased() != correctKey }.shuffled()
            let chosenDistractors = distractorPool.prefix(targetCount - 1)

            var options: [QuizOption] = [QuizOption(text: entry.answer, isCorrect: true)]
            options.append(contentsOf: chosenDistractors.map { QuizOption(text: $0, isCorrect: false) })
            options.shuffle()

            return QuizQuestion(
                id: UUID(),
                cardID: entry.card.id,
                question: entry.question,
                correctAnswer: entry.answer,
                explanation: entry.card.explanation,
                options: options
            )
        }
    }
}
