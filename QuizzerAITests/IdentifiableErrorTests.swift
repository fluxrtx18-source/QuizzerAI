import Testing
import Foundation
@testable import QuizzerAI

// MARK: - IdentifiableError Tests
//
// `IdentifiableError` is a thin wrapper that gives a plain `String` message an `Identifiable`
// identity so it can be passed to SwiftUI's `.alert(item:)` modifier. The key invariants are:
//   1. The wrapped message is stored and surfaced unchanged.
//   2. Every instance gets a distinct `UUID` id — SwiftUI uses `id` to decide when to
//      dismiss and re-present an alert, so duplicate ids would suppress alert re-presentation.

@Suite("IdentifiableError")
struct IdentifiableErrorTests {

    // MARK: - Message storage

    @Test("stores the provided message string verbatim")
    func storesMessage() {
        let error = IdentifiableError(message: "Something went wrong")
        #expect(error.message == "Something went wrong")
    }

    @Test("stores an empty message without modification")
    func storesEmptyMessage() {
        let error = IdentifiableError(message: "")
        #expect(error.message == "")
    }

    @Test("stores a multi-line message verbatim")
    func storesMultiLineMessage() {
        let msg = "Line 1\nLine 2\nLine 3"
        let error = IdentifiableError(message: msg)
        #expect(error.message == msg)
    }

    @Test("stores a unicode message verbatim")
    func storesUnicodeMessage() {
        let msg = "Fehler: Ungültige Eingabe 🚨"
        let error = IdentifiableError(message: msg)
        #expect(error.message == msg)
    }

    // MARK: - Identity (UUID uniqueness)

    @Test("id is a well-formed UUID")
    func idIsWellFormedUUID() {
        let error = IdentifiableError(message: "test")
        // UUID.uuidString is always 36 chars in 8-4-4-4-12 format (32 hex + 4 hyphens)
        #expect(error.id.uuidString.count == 36)
    }

    @Test("two instances with the same message have different ids")
    func sameMessageDifferentIDs() {
        let e1 = IdentifiableError(message: "duplicate")
        let e2 = IdentifiableError(message: "duplicate")
        // id is `let id = UUID()` — each init() call generates a fresh UUID
        #expect(e1.id != e2.id,
                "IdentifiableError must assign a new UUID per instance so SwiftUI can distinguish successive alerts with identical messages")
    }

    @Test("two instances with different messages also have different ids")
    func differentMessageDifferentIDs() {
        let e1 = IdentifiableError(message: "error A")
        let e2 = IdentifiableError(message: "error B")
        #expect(e1.id != e2.id)
    }

    @Test("id is stable — reading it twice returns the same UUID")
    func idIsStable() {
        let error = IdentifiableError(message: "stable")
        // `let id = UUID()` is a stored property; it must not regenerate on each access
        #expect(error.id == error.id)
    }
}
