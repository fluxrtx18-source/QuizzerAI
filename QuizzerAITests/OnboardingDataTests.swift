import Testing
@testable import QuizzerAI

// MARK: - OnboardingData unit tests
//
// Covers static data correctness and the headline personalisation logic.
// All tests are pure Swift — no SwiftUI, no UIKit, no side effects.

@Suite("PersonalisedSolutionData.headline(for:)")
struct HeadlineTests {

    @Test("Exam keyword triggers exam-ready headline")
    func examKeyword() {
        #expect(
            PersonalisedSolutionData.headline(for: "Ace an upcoming exam")
            == "Here's how QuizzerAI gets you exam-ready"
        )
    }

    @Test("Generic 'exam' substring also triggers exam headline")
    func examSubstring() {
        #expect(
            PersonalisedSolutionData.headline(for: "My exam prep goal")
            == "Here's how QuizzerAI gets you exam-ready"
        )
    }

    @Test("Memorize keyword triggers memory headline")
    func memorizeKeyword() {
        #expect(
            PersonalisedSolutionData.headline(for: "📚 Memorize lecture notes faster")
            == "Here's how QuizzerAI makes things stick"
        )
    }

    @Test("memory keyword triggers memory headline")
    func memoryKeyword() {
        #expect(
            PersonalisedSolutionData.headline(for: "🧠 Build long-term memory")
            == "Here's how QuizzerAI makes things stick"
        )
    }

    @Test("Unrecognised goal returns generic headline")
    func genericFallback() {
        #expect(
            PersonalisedSolutionData.headline(for: "💼 Professional certification")
            == "Here's how QuizzerAI works for you"
        )
    }

    @Test("Empty string returns generic headline")
    func emptyStringIsGeneric() {
        #expect(
            PersonalisedSolutionData.headline(for: "")
            == "Here's how QuizzerAI works for you"
        )
    }

    @Test("All returned headlines are non-empty")
    func allHeadlinesNonEmpty() {
        let goals = [
            "Ace an upcoming exam",
            "Memorize lecture notes faster",
            "Build long-term memory",
            "Professional certification",
            ""
        ]
        for goal in goals {
            #expect(!PersonalisedSolutionData.headline(for: goal).isEmpty)
        }
    }
}

// MARK: - SolutionItem content

@Suite("PersonalisedSolutionData.items")
struct SolutionItemTests {

    @Test("Items list has exactly 4 entries")
    func itemsCount() {
        #expect(PersonalisedSolutionData.items.count == 4)
    }

    @Test("All items have non-empty icon, painPoint, and solution")
    func allItemsHaveContent() {
        for item in PersonalisedSolutionData.items {
            #expect(!item.icon.isEmpty,     "icon is empty for item: \(item.painPoint)")
            #expect(!item.painPoint.isEmpty, "painPoint is empty")
            #expect(!item.solution.isEmpty,  "solution is empty for \(item.painPoint)")
        }
    }

    @Test("All item IDs are unique")
    func itemIDsUnique() {
        let ids = PersonalisedSolutionData.items.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

// MARK: - DemoFlashcards

@Suite("DemoFlashcards")
struct DemoFlashcardTests {

    @Test("Deck has exactly 3 demo cards")
    func demoCardCount() {
        #expect(DemoFlashcards.cards.count == 3)
    }

    @Test("All demo cards have non-empty text fields")
    func allCardsHaveContent() {
        for card in DemoFlashcards.cards {
            #expect(!card.subject.isEmpty,   "subject is empty")
            #expect(!card.question.isEmpty,  "question is empty")
            #expect(!card.answer.isEmpty,    "answer is empty")
            #expect(!card.accentHex.isEmpty, "accentHex is empty")
        }
    }

    @Test("All demo card accentHex strings are 7-char '#RRGGBB' format")
    func accentHexFormat() {
        for card in DemoFlashcards.cards {
            #expect(card.accentHex.hasPrefix("#"),  "accentHex missing # prefix: \(card.accentHex)")
            #expect(card.accentHex.count == 7,       "accentHex wrong length: \(card.accentHex)")
        }
    }

    @Test("All demo card IDs are unique")
    func idsAreUnique() {
        let ids = DemoFlashcards.cards.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

// MARK: - FeatureCard carousel

@Suite("FeatureCard.all")
struct FeatureCardTests {

    @Test("Carousel has exactly 3 feature cards")
    func carouselCount() {
        #expect(FeatureCard.all.count == 3)
    }

    @Test("All feature cards have non-empty content fields")
    func allCardsHaveContent() {
        for card in FeatureCard.all {
            #expect(!card.icon.isEmpty,      "icon empty for \(card.label)")
            #expect(!card.label.isEmpty,     "label empty")
            #expect(!card.headline.isEmpty,  "headline empty for \(card.label)")
            #expect(!card.body.isEmpty,      "body empty for \(card.label)")
            #expect(!card.accentHex.isEmpty, "accentHex empty for \(card.label)")
        }
    }

    @Test("All feature card IDs are unique")
    func idsAreUnique() {
        let ids = FeatureCard.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

// MARK: - OnboardingQuestions

@Suite("OnboardingQuestions")
struct OnboardingQuestionTests {

    @Test("Goal question speech bubble is non-empty")
    func goalSpeechBubbleNonEmpty() {
        #expect(!OnboardingQuestions.goal.speechBubble.isEmpty)
    }

    @Test("Goal question has exactly 6 options")
    func goalOptionsCount() {
        #expect(OnboardingQuestions.goal.options.count == 6)
    }

    @Test("Level question speech bubble is non-empty")
    func levelSpeechBubbleNonEmpty() {
        #expect(!OnboardingQuestions.level.speechBubble.isEmpty)
    }

    @Test("Level question has exactly 6 options")
    func levelOptionsCount() {
        #expect(OnboardingQuestions.level.options.count == 6)
    }

    @Test("Pain points speech bubble is non-empty")
    func painPointsSpeechBubbleNonEmpty() {
        #expect(!OnboardingPainPoints.speechBubble.isEmpty)
    }

    @Test("Pain points has exactly 7 options")
    func painPointsOptionsCount() {
        #expect(OnboardingPainPoints.options.count == 7)
    }

    @Test("All goal options are non-empty strings")
    func goalOptionsNonEmpty() {
        for option in OnboardingQuestions.goal.options {
            #expect(!option.isEmpty)
        }
    }

    @Test("All level options are non-empty strings")
    func levelOptionsNonEmpty() {
        for option in OnboardingQuestions.level.options {
            #expect(!option.isEmpty)
        }
    }
}

// MARK: - UserDefaultsKeys

@Suite("UserDefaultsKeys")
struct UserDefaultsKeysTests {

    @Test("All keys are non-empty strings")
    func keysNonEmpty() {
        #expect(!UserDefaultsKeys.onboardingComplete.isEmpty)
        #expect(!UserDefaultsKeys.appearanceMode.isEmpty)
        #expect(!UserDefaultsKeys.freeCardsUsed.isEmpty)
    }

    @Test("All keys are unique")
    func keysAreUnique() {
        let keys = [
            UserDefaultsKeys.onboardingComplete,
            UserDefaultsKeys.appearanceMode,
            UserDefaultsKeys.freeCardsUsed,
        ]
        #expect(Set(keys).count == keys.count)
    }
}
