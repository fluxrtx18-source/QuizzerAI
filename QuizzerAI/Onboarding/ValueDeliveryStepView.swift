import SwiftUI

/// Screen 10 — value delivery / viral moment.
/// Short processing animation reveals the user's "first deck" output.
/// The deck is gated behind the paywall on the next screen — sunk cost drives conversion.
struct ValueDeliveryStepView: View {
    var onContinue: () -> Void

    @State private var appeared = false

    private let cards = DemoFlashcards.cards
    private let shareText = "I just created flashcards in seconds with QuizzerAI! Scan any page and start studying instantly. 📚"

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 0) {
                    Spacer().frame(height: 52)

                    // ── Header ─────────────────────────────────────
                    VStack(spacing: 10) {
                        Text("Your first deck is ready! ✨")
                            .font(.system(size: 26, weight: .black))
                            .foregroundStyle(AppColor.textPrimary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Text("You studied \(cards.count) cards — here's what QuizzerAI made for you.")
                            .font(.system(size: 15))
                            .foregroundStyle(AppColor.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                    }

                    Spacer().frame(height: 32)

                    // ── Deck preview ───────────────────────────────
                    VStack(spacing: 12) {
                        ForEach(cards.indices, id: \.self) { idx in
                            DeckPreviewRow(card: cards[idx], index: idx + 1)
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer().frame(height: 24)

                    // ── Stats strip ────────────────────────────────
                    statsStrip

                    Spacer().frame(height: 16)

                    // ── Share button (viral moment) ────────────────
                    // ShareLink (iOS 16+) replaces the UIActivityViewController wrapper
                    // — fixes iPad crash caused by missing popoverPresentationController
                    // sourceView on the old UIViewControllerRepresentable approach.
                    ShareLink(item: shareText) {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Share with a friend")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(AppColor.brand)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(AppColor.brand.opacity(0.08), in: Capsule())
                    }

                    Spacer().frame(height: 120)
                }
            }
            .scrollIndicators(.hidden)

            // ── CTA ────────────────────────────────────────────────
            // "Keep my deck" was misleading — the deck shown is a demo preview,
            // not a real deck the user created. "Unlock your deck" is honest:
            // subscribing unlocks this content (sunk-cost framing without lying).
            VStack(spacing: 0) {
                Divider().opacity(0.4)
                Button(action: onContinue) {
                    HStack(spacing: 8) {
                        Text("Unlock your deck")
                            .font(.system(size: 17, weight: .semibold))
                        Text("→")
                            .font(.system(size: 17, weight: .semibold))
                            // Arrow is decorative — suppress so VoiceOver does not
                            // read "right arrow" between the button label and "button".
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppColor.brand, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .padding(.bottom, 20)
                .background(Color(UIColor.systemBackground))
            }
        }
    }

    // MARK: - Stats strip

    private var statsStrip: some View {
        HStack(spacing: 0) {
            StatPill(value: "\(cards.count)", label: "Cards")
            Divider().frame(height: 32)
            StatPill(value: "1", label: "Deck")
            Divider().frame(height: 32)
            StatPill(value: "0s", label: "Wait time")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(AppColor.brand.opacity(0.06))
        )
        .padding(.horizontal, 20)
    }
}

// MARK: - Deck Preview Row

private struct DeckPreviewRow: View {
    let card: DemoFlashcard
    let index: Int

    var body: some View {
        HStack(spacing: 14) {
            // Number badge
            ZStack {
                Circle()
                    .fill(Color(hex: card.accentHex).opacity(0.12))
                    .frame(width: 36, height: 36)
                Text("\(index)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: card.accentHex))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(card.subject)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: card.accentHex))
                    .tracking(0.8)
                    .textCase(.uppercase)
                Text(card.question)
                    .font(.system(size: 14))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundStyle(AppColor.textMuted)
                .accessibilityHidden(true) // decorative — question text is the semantic content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(UIColor.systemBackground))
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(AppColor.separator, lineWidth: 1)
        )
        // Combine child elements into a single accessible unit.
        // Without this, VoiceOver visits the number badge, subject label, and
        // question separately — three swipes to read one card preview row.
        // Combined, it reads: "Card 1, Physics: What is Newton's First Law?"
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Card \(index), \(card.subject): \(card.question)")
    }
}

// MARK: - Stat Pill

private struct StatPill: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .black))
                .foregroundStyle(AppColor.brand)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity)
    }
}


#Preview {
    ValueDeliveryStepView(onContinue: {})
}
