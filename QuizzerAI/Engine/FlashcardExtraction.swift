import Foundation
import FoundationModels

/// The structured output schema the on-device model fills in.
/// Uses Foundation Models structured-output API (iOS 26+).
@Generable
struct ExtractedFlashcard {
    /// A concise, self-contained question derived from the source material.
    @Guide(description: "A clear, testable question based on the image content. No more than 25 words.")
    var question: String

    /// The correct answer to the question.
    @Guide(description: "The direct answer. Factual, concise, 1-3 sentences maximum.")
    var answer: String

    /// Difficulty on a 1–5 scale. 1 = recall of a single fact; 5 = synthesis across concepts.
    @Guide(description: "Integer difficulty score: 1 (trivial recall) to 5 (deep synthesis). Must be 1, 2, 3, 4, or 5.")
    var difficulty: Int

    /// Extra context to show after the student reveals the answer. Nil when nothing useful to add.
    ///
    /// Declared `String?` rather than `String` so the model can legally return null/omit this
    /// field. A non-optional field that the model omits causes `session.respond(generating:)`
    /// to throw, failing the entire card extraction over a missing optional memo.
    @Guide(description: "Optional 1-sentence elaboration or memory hook. Omit (return null) if nothing useful to add.")
    var explanation: String?
}

/// 1–5 atomic flashcards extracted from a single scanned page.
/// Short notes yield 1–2 cards; dense textbook pages yield 3–5.
@Generable
struct ExtractedFlashcardSet {
    @Guide(description: "1 to 5 distinct, atomic flashcards extracted from the page, scaled to content density. Never repeat the same concept.", .count(1...5))
    var cards: [ExtractedFlashcard]
}
