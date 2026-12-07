import Testing
import Foundation
@testable import QuizzerAI

// MARK: - StringExtension Tests
//
// Covers every branch of `String.strippingLeadingEmoji`:
//
//   guard let spaceRange = range(of: " "),           ← branch A: no space → return self
//         prefix(1).unicodeScalars.first?.properties.isEmoji == true   ← branch B: not emoji → return self
//   else { return self }
//   return String(self[spaceRange.upperBound...])     ← happy path: strip up to first space
//
// The implementation strips everything from the START of the string through (and including)
// the *first* space, but only when the leading character carries the Unicode `isEmoji` property.

@Suite("StringExtension — strippingLeadingEmoji")
struct StringExtensionTests {

    // MARK: - Parameterized happy-path cases

    /// Each tuple is (input, expectedOutput).
    /// Using `zip` keeps the two arrays in lock-step so Swift Testing generates one
    /// sub-test per pair with a clear display name showing input → expected.
    @Test("strips emoji prefix and following space (parameterized)",
          arguments: zip(
            // inputs
            [
                "🎯 Math",
                "🏫 School Subjects",
                "📚 Reading List",
                "🇺🇸 Flag",          // regional-indicator emoji (two scalars)
                "👨‍💻 Code",          // ZWJ sequence — first scalar is still isEmoji
                "⭐️ Favourites",     // variation-selector emoji
                "🎯 First Second",  // multiple words — strips to after *first* space only
                "🎯 ",              // emoji + space + nothing → empty result
            ],
            // expected outputs
            [
                "Math",
                "School Subjects",
                "Reading List",
                "Flag",
                "Code",
                "Favourites",
                "First Second",
                "",
            ]
          ))
    func stripsLeadingEmojiAndSpace(input: String, expected: String) {
        #expect(input.strippingLeadingEmoji == expected)
    }

    // MARK: - Guard branch A: no space in string → return self unchanged

    @Test("emoji with no space returns unchanged")
    func emojiWithNoSpaceIsUnchanged() {
        #expect("🎯Math".strippingLeadingEmoji == "🎯Math")
    }

    @Test("single emoji character returns unchanged")
    func singleEmojiIsUnchanged() {
        #expect("🎯".strippingLeadingEmoji == "🎯")
    }

    @Test("empty string returns unchanged")
    func emptyStringIsUnchanged() {
        #expect("".strippingLeadingEmoji == "")
    }

    // MARK: - Guard branch B: leading character is not an emoji → return self unchanged

    @Test("plain ASCII text returns unchanged")
    func plainTextIsUnchanged() {
        #expect("Math".strippingLeadingEmoji == "Math")
    }

    @Test("text with internal space returns unchanged when first char is not emoji")
    func textWithInternalSpaceIsUnchanged() {
        #expect("Hello World".strippingLeadingEmoji == "Hello World")
    }

    @Test("digit leading character with space returns unchanged")
    func digitLeadingIsUnchanged() {
        #expect("1 Math".strippingLeadingEmoji == "1 Math")
    }

    @Test("leading space (non-emoji) returns unchanged")
    func leadingSpaceIsUnchanged() {
        // A space character itself has isEmoji == false
        #expect(" Math".strippingLeadingEmoji == " Math")
    }

    @Test("emoji in the middle of a string returns unchanged")
    func midStringEmojiIsUnchanged() {
        // Leading char 'H' is not emoji → guard fails at the isEmoji check
        #expect("Hello 🎯 World".strippingLeadingEmoji == "Hello 🎯 World")
    }

    // MARK: - Idempotency

    @Test("strippingLeadingEmoji is idempotent on a plain-text result")
    func idempotent() {
        let stripped = "🎯 Math".strippingLeadingEmoji   // → "Math"
        #expect(stripped.strippingLeadingEmoji == stripped)
    }
}
