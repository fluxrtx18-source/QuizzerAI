import SwiftUI

/// Interactive "Aha! Moment" onboarding step (before Paywall).
/// Phase 1: User taps "Scan Sample Page" on a miniature textbook note inside Nori's viewfinder.
/// Phase 2: Nori sweeps a live scan beam across the page and extracts 3 flashcards in ~1.1 s.
/// Phase 3: User flips through those 3 cards (tap to reveal, Again / Got it) before moving on.
struct AppDemoStepView: View {
    var onContinue: () -> Void

    private enum DemoPhase: Equatable {
        case samplePage
        case scanning
        case studying
        case completed
    }

    private let cards = DemoFlashcards.cards

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: DemoPhase = .samplePage
    @State private var scanBeamProgress: CGFloat = 0
    @State private var currentIndex = 0
    @State private var isFlipped = false
    @State private var appeared = false
    @State private var seenAnswers: Set<Int> = []
    @State private var advanceTask: Task<Void, Never>?
    @State private var scanTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(UIColor.systemBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer().frame(height: 52)

                // ── Header ─────────────────────────────────────────
                VStack(spacing: 8) {
                    Text(headerTitle)
                        .font(.system(size: 24, weight: .black))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.center)

                    Text(headerSubtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(AppColor.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)
                .animation(.easeOut(duration: 0.35).delay(0.05), value: appeared)

                Spacer().frame(height: 24)

                // ── Progress dots (studying & completed) ───────────
                if phase == .studying || phase == .completed {
                    HStack(spacing: 8) {
                        ForEach(cards.indices, id: \.self) { i in
                            Circle()
                                .fill(cardDotColor(for: i))
                                .frame(width: 8, height: 8)
                                .animation(
                                    .spring(response: 0.3),
                                    value: DotAnimationKey(index: currentIndex, seenAnswers: seenAnswers)
                                )
                        }
                    }
                    .accessibilityHidden(true)
                    .transition(.opacity)

                    Spacer().frame(height: 22)
                }

                // ── Stage content ──────────────────────────────────
                Group {
                    switch phase {
                    case .samplePage, .scanning:
                        samplePagePreview
                            .padding(.horizontal, 24)
                            .transition(.asymmetric(
                                insertion: .opacity,
                                removal: .scale(scale: 0.94).combined(with: .opacity)
                            ))
                    case .studying:
                        flipCard
                            .padding(.horizontal, 24)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))
                    case .completed:
                        completionView
                            .padding(.horizontal, 24)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }
                .opacity(appeared ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.12), value: appeared)

                Spacer()
            }

            // ── Bottom controls ────────────────────────────────────
            switch phase {
            case .samplePage:
                scanSampleCTA
                    .padding(.bottom, 32)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .scanning:
                scanningStatusPill
                    .padding(.bottom, 56)
                    .transition(.opacity)
            case .studying:
                bottomControls
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .completed:
                continueCTA
                    .padding(.bottom, 32)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.36), value: phase)
        .sensoryFeedback(.impact(weight: .light), trigger: isFlipped)
        .sensoryFeedback(.impact(weight: .medium), trigger: phase)
        .onAppear { appeared = true }
        .onDisappear {
            advanceTask?.cancel()
            scanTask?.cancel()
        }
    }

    // MARK: - Dynamic Copy

    private var headerTitle: LocalizedStringKey {
        switch phase {
        case .samplePage: "See Nori in action"
        case .scanning:   "Scanning sample page…"
        case .studying:   "3 cards ready — tap to flip"
        case .completed:  "Session complete"
        }
    }

    private var headerSubtitle: LocalizedStringKey {
        switch phase {
        case .samplePage: "Tap below to turn this sample page into 3 flashcards offline."
        case .scanning:   "On-device AI is extracting key concepts."
        case .studying:   "Tap the card to see the answer"
        case .completed:  "You just scanned a page and studied 3 cards in seconds."
        }
    }

    // MARK: - Phase 1 & 2: Sample Note + Live Scan Beam

    private var samplePagePreview: some View {
        ZStack {
            // Miniature textbook note card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("CHAPTER 4 · STUDY NOTES", systemImage: "doc.text.fill")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(AppColor.brand)
                    Spacer()
                    Text("1 page → 3 cards")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                }

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 10) {
                    noteLine(badge: "1", text: "Mitochondria generate ATP via oxidative phosphorylation.")
                    noteLine(badge: "2", text: "Active recall boosts long-term retention over re-reading.")
                    noteLine(badge: "3", text: "Spaced repetition schedules reviews right before forgetting.")
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .frame(height: 280)
            .liquidGlassCard(cornerRadius: 24)
            .overlay(
                ViewfinderCorners()
                    .stroke(
                        AppColor.brand.opacity(phase == .scanning ? 0.95 : 0.45),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                    .padding(10)
            )

            // Animated laser scan beam during .scanning
            if phase == .scanning {
                GeometryReader { geo in
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    AppColor.brand.opacity(0),
                                    AppColor.brand.opacity(0.65),
                                    AppColor.brand.opacity(0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: 44)
                        .offset(y: scanBeamProgress * (geo.size.height - 44))
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .allowsHitTesting(false)
            }
        }
    }

    private func noteLine(badge: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(badge)
                .font(.caption2.weight(.bold))
                .foregroundStyle(AppColor.onBrand)
                .frame(width: 20, height: 20)
                .background(AppColor.brand, in: Circle())
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var scanSampleCTA: some View {
        VStack(spacing: 10) {
            Button(action: runSampleScan) {
                Label("Scan Sample Page", systemImage: "viewfinder")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppColor.brand, in: Capsule())
            }
            .padding(.horizontal, 24)

            Text("Instant offline demo · No camera needed yet")
                .font(.caption)
                .foregroundStyle(AppColor.textMuted)
        }
    }

    private var scanningStatusPill: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(AppColor.brand)
            Text("Nori is reading the page…")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColor.textPrimary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 24)
    }

    private func runSampleScan() {
        phase = .scanning
        scanBeamProgress = 0

        if !reduceMotion {
            withAnimation(.easeInOut(duration: 0.95)) {
                scanBeamProgress = 1.0
            }
        }

        scanTask?.cancel()
        scanTask = Task { @MainActor in
            let waitMs = reduceMotion ? 350 : 1_050
            do {
                try await Task.sleep(for: .milliseconds(waitMs))
            } catch {
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                phase = .studying
            }
        }
    }

    // MARK: - Flip Card

    private var flipCard: some View {
        let card = cards[currentIndex]
        return ZStack {
            CardFace(
                subject: card.subject,
                text: card.question,
                isAnswer: false,
                accentHex: card.accentHex
            )
            .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .opacity(isFlipped ? 0 : 1)

            CardFace(
                subject: card.subject,
                text: card.answer,
                isAnswer: true,
                accentHex: card.accentHex
            )
            .rotation3DEffect(.degrees(isFlipped ? 0 : -180), axis: (x: 0, y: 1, z: 0))
            .opacity(isFlipped ? 1 : 0)
        }
        .onTapGesture {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                isFlipped.toggle()
            }
            if isFlipped {
                seenAnswers.insert(currentIndex)
            }
        }
        .id(currentIndex)
        .accessibilityLabel(isFlipped
            ? "Answer: \(card.answer)"
            : "Question: \(card.question). Tap to reveal the answer.")
        .accessibilityHint(isFlipped ? "Tap to flip back" : "Double tap to reveal the answer")
    }

    // MARK: - Bottom controls (shown while studying)

    private var bottomControls: some View {
        VStack(spacing: 12) {
            if isFlipped {
                HStack(spacing: 14) {
                    Button {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                            isFlipped = false
                        }
                    } label: {
                        Label("Again", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColor.destructive)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppColor.destructive.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        advanceCard()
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
            }

            Text(isFlipped ? "Tap card to flip back" : "Tap the card to reveal the answer")
                .font(.system(size: 13))
                .foregroundStyle(AppColor.textMuted)
        }
        .animation(.easeInOut(duration: 0.25), value: isFlipped)
    }

    // MARK: - Continue CTA (shown after all cards studied)

    private var continueCTA: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.4)
            Button(action: onContinue) {
                Text("See your first deck →")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppColor.brand, in: Capsule())
            }
            .accessibilityLabel("Continue to your first deck")
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .padding(.bottom, 20)
            .background(Color(UIColor.systemBackground))
        }
    }

    // MARK: - Completion view

    private var completionView: some View {
        VStack(spacing: 24) {
            ZStack {
                ForEach(cards.indices.reversed(), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color(hex: cards[i].accentHex).opacity(0.12))
                        .frame(height: 160)
                        .offset(y: CGFloat(i - 1) * 10)
                        .scaleEffect(1.0 - CGFloat(cards.count - 1 - i) * 0.04)
                }
            }
            .frame(height: 200)

            VStack(spacing: 8) {
                Text("\(cards.count) cards studied")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Now imagine scanning a full chapter in 30 seconds.")
                    .font(.system(size: 15))
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Helpers

    private func cardDotColor(for index: Int) -> Color {
        if index < currentIndex || phase == .completed {
            return AppColor.brand
        } else if index == currentIndex {
            return seenAnswers.contains(index) ? AppColor.brand.opacity(0.5) : AppColor.separator
        } else {
            return AppColor.separator
        }
    }

    private func advanceCard() {
        let next = currentIndex + 1
        withAnimation(.easeInOut(duration: 0.3)) {
            isFlipped = false
        }
        advanceTask?.cancel()
        advanceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                return
            }
            withAnimation(.easeInOut(duration: 0.38)) {
                if next < cards.count {
                    currentIndex = next
                } else {
                    phase = .completed
                }
            }
        }
    }
}

// MARK: - Viewfinder Corner Brackets

private struct ViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let len: CGFloat = 22
        var p = Path()

        // Top-left
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))

        // Top-right
        p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))

        // Bottom-right
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - len, y: rect.maxY))

        // Bottom-left
        p.move(to: CGPoint(x: rect.minX + len, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - len))

        return p
    }
}

// MARK: - Card Face

private struct CardFace: View {
    let subject: String
    let text: String
    let isAnswer: Bool
    let accentHex: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(subject.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(Color(hex: accentHex))
                Spacer()
                Image(systemName: isAnswer ? "lightbulb.fill" : "questionmark.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: accentHex).opacity(0.6))
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            Spacer()

            Text(text)
                .font(.system(size: isAnswer ? 16 : 18, weight: isAnswer ? .regular : .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 24)

            Spacer()

            if !isAnswer {
                Text("Tap to reveal")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: accentHex).opacity(0.5))
                    .padding(.bottom, 16)
            } else {
                Spacer().frame(height: 16)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(isAnswer
                      ? Color(hex: accentHex).opacity(0.06)
                      : Color(UIColor.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(Color(hex: accentHex).opacity(isAnswer ? 0.3 : 0.15), lineWidth: 1.5)
        )
    }
}

private struct DotAnimationKey: Equatable {
    let index: Int
    let seenAnswers: Set<Int>
}

#Preview {
    AppDemoStepView(onContinue: {})
}
