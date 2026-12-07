import Testing
import Foundation
@testable import QuizzerAI

// MARK: - AppTheme & Manual Card Tests

@Suite("AppTheme (Pure Liquid Glass + 3 Themes)")
struct AppThemeTests {

    @Test("Exactly 4 themes exist: Pure Glass, Solar Amber, Deep Ocean, Signal Lime")
    func themeCountAndOrder() {
        #expect(AppTheme.allCases.count == 4)
        #expect(AppTheme.pureGlass.rawValue  == 0)
        #expect(AppTheme.solarAmber.rawValue == 1)
        #expect(AppTheme.deepOcean.rawValue  == 2)
        #expect(AppTheme.signalLime.rawValue == 3)
    }

    @Test("All themes have distinct non-empty labels, icons, and valid hex swatches")
    func labelsIconsAndSwatches() {
        let labels = AppTheme.allCases.map(\.label)
        let icons  = AppTheme.allCases.map(\.icon)
        #expect(Set(labels).count == AppTheme.allCases.count)
        #expect(Set(icons).count  == AppTheme.allCases.count)
        for theme in AppTheme.allCases {
            #expect(!theme.label.isEmpty)
            #expect(!theme.icon.isEmpty)
            #expect(theme.swatchHex.hasPrefix("#"))
            #expect(theme.swatchHex.count == 7)
        }
    }

    @Test("All themes survive rawValue round-trip", arguments: AppTheme.allCases)
    func rawValueRoundTrip(theme: AppTheme) throws {
        let recovered = try #require(AppTheme(rawValue: theme.rawValue))
        #expect(recovered == theme)
    }
}

@Suite("Manual Card & Multi-Card Ordering")
struct ManualAndMultiCardTests {

    @Test("Manual card starts active with zero SM-2 history and is immediately due")
    func manualCardDefaults() {
        let deck = Deck(title: "Biology")
        let card = Flashcard()
        card.question = "What is ATP?"
        card.answer = "Adenosine triphosphate, the primary energy currency of the cell."
        card.difficulty = 2
        card.state = .active
        card.deck = deck

        #expect(card.state == .active)
        #expect(card.isDue == true)
        #expect(card.easeFactor == 2.5)
        #expect(card.intervalDays == 0)
        #expect(card.reviewCount == 0)
    }

    @Test("Sibling cards extracted from a single scan preserve deterministic capture ordering")
    func multiCardSiblingOrdering() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let cards: [Flashcard] = (0..<4).map { offset in
            let c = Flashcard()
            c.capturedAt = baseDate.addingTimeInterval(Double(offset) * 0.001)
            c.question = "Q\(offset + 1)"
            c.answer = "A\(offset + 1)"
            c.state = .active
            return c
        }
        let sorted = cards.sorted { $0.capturedAt < $1.capturedAt }
        #expect(sorted.map(\.question) == ["Q1", "Q2", "Q3", "Q4"])
    }
}
