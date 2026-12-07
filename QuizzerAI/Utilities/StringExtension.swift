import Foundation

// MARK: - Emoji stripping

extension String {
    /// Strips a leading emoji character and its following space.
    ///
    /// Onboarding option strings are formatted as "emoji text" (e.g. "📚 Memorize…").
    /// Stripping the emoji produces a cleaner VoiceOver label — screen readers already
    /// narrate emoji by their Unicode name (e.g. "books emoji"), which is noisy when
    /// it precedes the substantive content of the option.
    ///
    /// Used by `QuestionStepView.OptionCard` and `PainPointsStepView.PainPointCard`
    /// for their `.accessibilityLabel` modifiers.
    var strippingLeadingEmoji: String {
        // `isEmoji` is also true for ASCII digits, '#' and '*' (keycap bases), so
        // require a scalar beyond the Latin-1 range to treat it as a real emoji.
        guard let spaceRange = range(of: " "),
              let first = unicodeScalars.first,
              first.properties.isEmoji, first.value > 0xFF else {
            return self
        }
        return String(self[spaceRange.upperBound...])
    }
}
