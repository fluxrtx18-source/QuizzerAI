import SwiftUI
import SwiftData
import os

// MARK: - Shared palette helper

/// Maps a card's stable UUID byte to one of 8 brand-palette colours.
///
/// Uses `uuid.0` (first raw byte of the raw-tuple representation) rather than
/// `hashValue` — Swift 4.2+ randomises `Hasher` per process so the same card
/// receives a different colour on every launch with `hashValue`. The UUID's
/// first byte is stable, intrinsic to the identifier, and uniformly distributed
/// across the 8-colour palette without any modular-arithmetic bias for small N.
///
/// `fileprivate` scope — shared by `CramModeView` and `CramCompletionView`,
/// both of which live in this file. Previously duplicated in both types; a
/// palette update in one silently diverged from the other.
fileprivate func cardAccentColor(for card: Flashcard) -> Color {
    let palette = ["#0EA5E9", "#10B981", "#F59E0B", "#FF6B6B", "#00C6FF", "#F43F5E", "#EC4899", "#14B8A6"]
    let index = Int(card.id.uuid.0) % palette.count
    return Color(hex: palette[index])
}

struct CramModeView: View {
    let deck: Deck
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(StudyStreakManager.self) private var streakManager
    @Environment(StoreManager.self) private var store

    @State private var currentIndex = 0
    @State private var isFlipped = false
    @State private var showExplanation = false
    @State private var correctCount = 0
    @State private var sessionDone = false
    @State private var appeared = false
    @State private var showPaywall = false
    @State private var editTarget: Flashcard?
    /// Tracks SM-2 mutations not yet flushed to the SwiftData store.
    /// Save fires every 5 answers to avoid per-answer @Query invalidation;
    /// .onDisappear performs a safety flush of any remaining mutations.
    @State private var unsavedAnswerCount = 0

    /// Snapshot of active cards taken once on appear — avoids re-filtering/sorting
    /// `deck.activeFlashcards` on every body evaluation during the cram session.
    @State private var cards: [Flashcard] = []
    /// Stored so a rapid double-tap on "Got it" cancels the previous 150 ms
    /// delay Task before it fires, preventing a double index advance.
    @State private var advanceTask: Task<Void, Never>?
    @State private var missedCurrentCard = false
    @State private var simpleExplanation: String? = nil
    @State private var isExplaining = false
    @State private var explainTask: Task<Void, Never>?

    private var currentCard: Flashcard? {
        guard currentIndex < cards.count else { return nil }
        return cards[currentIndex]
    }

    var body: some View {
        ZStack {
            Color("BG").ignoresSafeArea()

            if sessionDone || cards.isEmpty {
                completionView
            } else {
                VStack(spacing: 0) {
                    progressBar
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.3).delay(0.05), value: appeared)

                    Spacer().frame(height: 24)

                    // Header
                    VStack(spacing: 8) {
                        Text("Card \(currentIndex + 1) of \(cards.count)")
                            .font(.system(size: 24, weight: .black))
                            .monospacedDigit()
                            .foregroundStyle(AppColor.textPrimary)
                        Text("Tap the card to reveal the answer")
                            .font(.system(size: 15))
                            .foregroundStyle(AppColor.textMuted)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 12)
                    .animation(.easeOut(duration: 0.35).delay(0.1), value: appeared)

                    Spacer().frame(height: 24)

                    // Card
                    cardArea
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.4).delay(0.15), value: appeared)

                    Spacer()

                    // Bottom controls
                    answerControls
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.35).delay(0.3), value: appeared)
                }
                .frame(maxWidth: 580)
            }
        }
        .navigationBarBackButtonHidden(sessionDone)
        .navigationTitle("Cram Mode")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .light), trigger: isFlipped)
        .sensoryFeedback(.success, trigger: correctCount)
        .toolbar {
            if !sessionDone, let card = currentCard {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editTarget = card
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("Edit card")
                }
            }
        }
        .onAppear {
            advanceTask?.cancel()
            cards = deck.activeFlashcards
            currentIndex = 0
            correctCount = 0
            unsavedAnswerCount = 0
            isFlipped = false
            showExplanation = false
            sessionDone = false
            appeared = true
        }
        .onDisappear {
            advanceTask?.cancel()
            // Safety flush: persist any SM-2 mutations that didn't reach the
            // batch-5 threshold (e.g. user dismisses after answering 3 cards).
            if unsavedAnswerCount > 0 {
                do { try modelContext.save() } catch { AppLog.ui.warning("CramMode onDisappear save failed: \(error.localizedDescription, privacy: .public)") }
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallRouter { showPaywall = false }
        }
        .sheet(item: $editTarget) { card in
            CardEditorSheet(mode: .edit(card))
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(AppColor.separator)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(AppColor.brand)
                    .scaleEffect(
                        x: CGFloat(currentIndex) / CGFloat(max(cards.count, 1)),
                        anchor: .leading
                    )
                    .animation(.spring(), value: currentIndex)
            }
            .frame(height: 4)
            .padding(.horizontal, 20)
    }

    // MARK: - Card Area

    private var cardArea: some View {
        let accent = currentCard.map { cardAccentColor(for: $0) } ?? AppColor.brand

        return ZStack {
            // FRONT — question
            CramCardFace(
                subject: deck.title,
                text: currentCard?.question ?? "No question extracted",
                accent: accent,
                difficulty: currentCard?.difficulty
            )
            .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .opacity(isFlipped ? 0 : 1)

            // BACK — answer + explanation
            CramCardBack(
                subject: deck.title,
                question: currentCard?.question ?? "",
                answer: currentCard?.answer ?? "",
                explanation: currentCard?.explanation,
                accent: accent,
                showExplanation: $showExplanation
            )
            .rotation3DEffect(.degrees(isFlipped ? 0 : -180), axis: (x: 0, y: 1, z: 0))
            .opacity(isFlipped ? 1 : 0)
        }
        // No implicit .animation modifier here — the flip is driven exclusively
        // by withAnimation in flipCard(), which is the single source of truth.
        // A second .animation(value: isFlipped) on the ZStack would double-fire
        // the spring and produce a stuttered, erratic flip on every tap.
        .onTapGesture { flipCard() }
        .accessibilityAddTraits(.isButton)
        .id(currentIndex)
        .padding(.horizontal, 20)
        .accessibilityLabel(
            isFlipped
                ? "Answer: \(currentCard?.answer ?? "No answer")"
                : "Question: \(currentCard?.question ?? "No question")"
        )
        .accessibilityHint("Tap to flip the card")
    }

    // MARK: - Answer Controls

    @ViewBuilder
    private var answerControls: some View {
        VStack(spacing: 12) {
            if missedCurrentCard {
                VStack(spacing: 10) {
                    if let text = simpleExplanation {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Nori's simple explanation", systemImage: "lightbulb.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppColor.brand)
                            Text(text)
                                .font(.subheadline)
                                .foregroundStyle(AppColor.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassCard(cornerRadius: 16)
                    }

                    HStack(spacing: 12) {
                        if simpleExplanation == nil {
                            Button(action: requestSimpleExplanation) {
                                HStack(spacing: 6) {
                                    if isExplaining {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "lightbulb.min")
                                    }
                                    Text(isExplaining ? "Thinking…" : "Explain simply")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundStyle(AppColor.brand)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(AppColor.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .disabled(isExplaining)
                        }

                        Button(action: advanceToNextCard) {
                            Label("Next", systemImage: "arrow.right")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppColor.onBrand)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(AppColor.brand, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if isFlipped {
                HStack(spacing: 14) {
                    Button {
                        recordAnswer(correct: false)
                    } label: {
                        Label("Again", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColor.destructive)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppColor.destructive.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        recordAnswer(correct: true)
                    } label: {
                        Label("Got it", systemImage: "checkmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColor.success)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppColor.success.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(.horizontal, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))

                Text("Tap card to flip back")
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.bottom, 40)
            } else {
                Text("Tap the card to reveal the answer")
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.bottom, 40)
            }
        }
    }

    // MARK: - Completion View

    private var completionView: some View {
        CramCompletionView(
            cards: cards,
            correctCount: correctCount,
            isPro: store.isPro,
            onShowPaywall: { showPaywall = true },
            onDismiss: { dismiss() }
        )
    }

    // MARK: - Helpers

    private func flipCard() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            isFlipped.toggle()
            if !isFlipped { showExplanation = false }
        }
    }

    private func recordAnswer(correct: Bool) {
        guard let card = currentCard else { return }

        // Delegate all SM-2 math, stat updates, and streak recording to ReviewService.
        // The service mutates `card` and `deck` in-place; it does NOT call save() —
        // the batch-save logic below is the caller's responsibility.
        ReviewService.record(
            correct: correct,
            for: card,
            deck: deck,
            isPro: store.isPro,
            streakManager: streakManager
        )

        // Update the session score displayed in the completion screen.
        if correct { correctCount += 1 }

        // SM-2 state (easeFactor, intervalDays, nextReviewDate, reviewCount) was mutated
        // in-memory above before this save. If save() fails, the in-memory model graph
        // holds the post-mutation state but the on-disk store retains the pre-mutation
        // values. On the next cold launch SwiftData reloads from disk, which heals the
        // inconsistency — the card surfaces for review again and SM-2 resumes from the
        // stored (pre-failure) state. Accepted limitation: one review cycle may be "lost"
        // on a save failure. Do NOT rollback() here — that would also undo
        // streakManager state and leave reviewCount at 0 permanently (worse than "lost").
        //
        // Batch write: save every 5 answers instead of on every card flip.
        // Each save() triggers a SwiftData store write + @Query invalidation across
        // ALL views, causing unnecessary re-renders of DecksView, HistorySheet, etc.
        // Batching to 5 reduces that overhead by ~80 % for a typical 20-card session.
        // .onDisappear performs a safety flush for any remaining uncommitted mutations.
        unsavedAnswerCount += 1
        if unsavedAnswerCount.isMultiple(of: 5) {
            do { try modelContext.save() } catch { AppLog.ui.warning("CramMode save failed: \(error.localizedDescription, privacy: .public)") }
            unsavedAnswerCount = 0
        }

        // On "Again", pause briefly so the user can tap Nori's "Explain simply"
        // before advancing to the next card.
        if !correct {
            withAnimation(.easeInOut(duration: 0.25)) {
                missedCurrentCard = true
            }
            return
        }

        advanceToNextCard()
    }

    private func advanceToNextCard() {
        explainTask?.cancel()
        withAnimation {
            isFlipped = false
            showExplanation = false
            missedCurrentCard = false
            simpleExplanation = nil
            isExplaining = false
        }

        advanceTask?.cancel()
        advanceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.38)) {
                if currentIndex + 1 >= cards.count {
                    sessionDone = true
                } else {
                    currentIndex += 1
                }
            }
        }
    }

    private func requestSimpleExplanation() {
        guard let card = currentCard else { return }
        isExplaining = true
        explainTask?.cancel()
        explainTask = Task { @MainActor in
            let text = await AIEngine.shared.explainSimply(
                question: card.question ?? "",
                answer: card.answer ?? "",
                existingExplanation: card.explanation
            )
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                simpleExplanation = text
                isExplaining = false
            }
        }
    }

}

// MARK: - Completion View

/// Full-screen post-session summary: mini card stack, score, optional upgrade nudge,
/// and "Back to deck" CTA.
///
/// Extracted from `CramModeView` so SwiftUI can diff `cards`, `correctCount`, and
/// `isPro` independently of in-session state (`currentIndex`, `isFlipped`, etc.).
/// Both views share the file-level `cardAccentColor(for:)` helper (see MARK above).
private struct CramCompletionView: View {
    let cards: [Flashcard]
    let correctCount: Int
    let isPro: Bool
    let onShowPaywall: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                // Mini card stack — up to 3 cards fanned behind each other.
                // `cards.prefix(3).indices` avoids Array(enumerated()) allocation;
                // prefix(3) indices are always 0..<min(3, count) so cards[i] is safe.
                ZStack {
                    ForEach(cards.prefix(3).indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 20)
                            .fill(cardAccentColor(for: cards[i]).opacity(0.12))
                            .frame(height: 160)
                            .offset(y: CGFloat(i) * 10)
                            .scaleEffect(1.0 - CGFloat(2 - i) * 0.04)
                    }
                }
                .frame(height: 200)

                VStack(spacing: 8) {
                    Text("Session complete")
                        .font(.system(size: 24, weight: .black))
                        .foregroundStyle(AppColor.textPrimary)

                    Text("\(correctCount) / \(cards.count) correct")
                        .font(.system(size: 18, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppColor.brand)

                    Text("You just studied \(cards.count) cards.")
                        .font(.system(size: 15))
                        .foregroundStyle(AppColor.textMuted)
                }
            }

            Spacer()

            // Post-session upgrade prompt for free users
            if !isPro {
                postSessionUpgradeCard
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
            }

            // Done CTA
            VStack(spacing: 0) {
                Divider().opacity(0.4)
                Button(action: onDismiss) {
                    Text("Back to deck →")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppColor.onBrand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppColor.brand, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .padding(.bottom, 20)
            }
        }
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    // MARK: - Post-Session Upgrade Card

    private var postSessionUpgradeCard: some View {
        Button(action: onShowPaywall) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(AppColor.brand.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppColor.brand)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Unlock smart scheduling")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Pro uses spaced repetition to show cards at the perfect time")
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.textMuted)
                        .lineLimit(2)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(AppColor.brand.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(AppColor.brand.opacity(0.15), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Accent Colour

}

// MARK: - Card Face (Front)

private struct CramCardFace: View {
    let subject: String
    let text: String
    let accent: Color
    let difficulty: Int?

    var body: some View {
        VStack(spacing: 0) {
            // Subject tag
            HStack {
                Text(subject.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(accent)
                Spacer()
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(accent.opacity(0.6))
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            // Difficulty bar
            if let d = difficulty, d > 0 {
                let clamped = min(max(d, 1), 5)
                HStack(spacing: 3) {
                    ForEach(1...5, id: \.self) { i in
                        Capsule()
                            .fill(i <= clamped ? accent : accent.opacity(0.15))
                            .frame(width: 20, height: 5)
                    }
                }
                .padding(.top, 14)
            }

            Spacer()

            Text(text)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 24)

            Spacer()

            Text("Tap to reveal")
                .font(.system(size: 12))
                .foregroundStyle(accent.opacity(0.5))
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 320)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(UIColor.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 6)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(accent.opacity(0.15), lineWidth: 1.5)
        }
    }
}

// MARK: - Card Back (Answer + Explanation)

private struct CramCardBack: View {
    let subject: String
    let question: String
    let answer: String
    let explanation: String?
    let accent: Color
    @Binding var showExplanation: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Subject tag
            HStack {
                Text(subject.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(accent)
                Spacer()
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(accent.opacity(0.6))
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Question recap
                    Text(question)
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Divider()

                    // Answer
                    Text(answer)
                        .font(.system(size: 16, weight: .regular))
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // Explanation toggle
                    if let exp = explanation, !exp.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showExplanation.toggle()
                            }
                        } label: {
                            HStack {
                                Text(showExplanation ? "Hide explanation" : "Show explanation")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
                                Image(systemName: showExplanation ? "chevron.up" : "chevron.down")
                                    .font(.caption)
                                    .foregroundStyle(accent)
                            }
                        }

                        if showExplanation {
                            Text(exp)
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 320)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(accent.opacity(0.06))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 6)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(accent.opacity(0.3), lineWidth: 1.5)
        }
    }
}
