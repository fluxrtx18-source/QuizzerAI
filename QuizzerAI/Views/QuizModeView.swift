import SwiftUI
import SwiftData
import os

/// Instant 4-choice quiz mode generated purely from the deck's existing flashcards
/// (zero extra LLM calls). Updates SM-2 progress and daily streak via `ReviewService`,
/// and offers Nori's offline "Explain simply" helper whenever an answer is missed.
struct QuizModeView: View {
    let deck: Deck

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(StoreManager.self) private var store
    @Environment(StudyStreakManager.self) private var streakManager

    @State private var questions: [QuizQuestion] = []
    @State private var currentIndex = 0
    @State private var selectedOptionID: UUID? = nil
    @State private var correctCount = 0
    @State private var sessionDone = false
    @State private var correctFeedbackTrigger = 0
    @State private var wrongFeedbackTrigger = 0
    @State private var simpleExplanation: String? = nil
    @State private var isExplaining = false
    @State private var explainTask: Task<Void, Never>?

    private let optionLetters = ["A", "B", "C", "D"]

    private var currentQuestion: QuizQuestion? {
        guard currentIndex < questions.count else { return nil }
        return questions[currentIndex]
    }

    private var hasAnswered: Bool { selectedOptionID != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                Color("BG").ignoresSafeArea()

                if questions.isEmpty {
                    ContentUnavailableView(
                        "Need at least 2 active cards",
                        systemImage: "list.bullet.clipboard",
                        description: Text("Scan or add a second card to unlock 4-choice Quiz Mode.")
                    )
                } else if sessionDone {
                    completionView
                } else if let q = currentQuestion {
                    quizBody(for: q)
                }
            }
            .navigationTitle("Quiz Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: correctFeedbackTrigger)
            .sensoryFeedback(.error, trigger: wrongFeedbackTrigger)
            .onAppear {
                if questions.isEmpty {
                    questions = QuizGenerator.generate(from: deck.activeFlashcards)
                }
            }
            .onDisappear {
                explainTask?.cancel()
                do { try modelContext.save() } catch {
                    AppLog.ui.warning("QuizMode dismiss save failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    // MARK: - Active Question View

    private func quizBody(for q: QuizQuestion) -> some View {
        VStack(spacing: 0) {
            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppColor.separator)
                    Capsule()
                        .fill(AppColor.brand)
                        .frame(width: geo.size.width * CGFloat(currentIndex + (hasAnswered ? 1 : 0)) / CGFloat(max(questions.count, 1)))
                        .animation(.spring(response: 0.35), value: currentIndex)
                        .animation(.spring(response: 0.35), value: hasAnswered)
                }
            }
            .frame(height: 5)
            .padding(.horizontal, 20)
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Counter
                    HStack {
                        Text("Question \(currentIndex + 1) of \(questions.count)")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppColor.textMuted)
                        Spacer()
                        Text("\(correctCount) correct")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppColor.success)
                    }

                    // Question Card
                    Text(q.question)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .liquidGlassCard(cornerRadius: 20)

                    // 2–4 Answer Options
                    VStack(spacing: 10) {
                        ForEach(Array(q.options.enumerated()), id: \.element.id) { idx, option in
                            optionRow(
                                letter: idx < optionLetters.count ? optionLetters[idx] : "•",
                                option: option
                            )
                        }
                    }

                    // Nori "Explain simply" follow-up when user misses a question
                    if let selectedID = selectedOptionID,
                       let chosen = q.options.first(where: { $0.id == selectedID }),
                       !chosen.isCorrect {
                        explainSimplySection(for: q)
                    }
                }
                .padding(20)
            }

            if hasAnswered {
                VStack(spacing: 0) {
                    Divider().opacity(0.4)
                    Button(action: advance) {
                        Text(currentIndex + 1 >= questions.count ? "See Results" : "Next Question")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppColor.onBrand)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(AppColor.brand, in: Capsule())
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(.ultraThinMaterial)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 620)
    }

    private func optionRow(letter: String, option: QuizOption) -> some View {
        let isSelected = selectedOptionID == option.id
        let borderColor: Color = {
            guard hasAnswered else { return AppColor.separator }
            if option.isCorrect { return AppColor.success }
            if isSelected { return AppColor.destructive }
            return AppColor.separator.opacity(0.5)
        }()
        let fillColor: Color = {
            guard hasAnswered else { return Color("CardBG") }
            if option.isCorrect { return AppColor.success.opacity(0.12) }
            if isSelected { return AppColor.destructive.opacity(0.12) }
            return Color("CardBG").opacity(0.6)
        }()

        return Button {
            guard !hasAnswered else { return }
            select(option)
        } label: {
            HStack(spacing: 12) {
                Text(letter)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(
                        hasAnswered && option.isCorrect ? .white :
                        (hasAnswered && isSelected ? .white : AppColor.textPrimary)
                    )
                    .frame(width: 28, height: 28)
                    .background(
                        hasAnswered && option.isCorrect ? AppColor.success :
                        (hasAnswered && isSelected ? AppColor.destructive : AppColor.separator.opacity(0.6)),
                        in: Circle()
                    )

                Text(option.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer()

                if hasAnswered && option.isCorrect {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppColor.success)
                } else if hasAnswered && isSelected && !option.isCorrect {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppColor.destructive)
                }
            }
            .padding(14)
            .background(fillColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: hasAnswered && (option.isCorrect || isSelected) ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(hasAnswered)
    }

    // MARK: - Nori "Explain simply"

    private func explainSimplySection(for q: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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
            } else {
                Button {
                    requestSimpleExplanation(for: q)
                } label: {
                    HStack(spacing: 8) {
                        if isExplaining {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Image(systemName: "lightbulb.min")
                        }
                        Text(isExplaining ? "Thinking of a simple example…" : "Explain simply")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(AppColor.brand)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppColor.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isExplaining)
            }
        }
    }

    // MARK: - Completion View

    private var completionView: some View {
        let accuracy = questions.isEmpty ? 0 : Int((Double(correctCount) / Double(questions.count)) * 100)
        return VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(AppColor.brand.opacity(0.12))
                    .frame(width: 96, height: 96)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(AppColor.brand)
            }

            VStack(spacing: 8) {
                Text("Quiz complete")
                    .font(.title.weight(.black))
                    .foregroundStyle(AppColor.textPrimary)
                Text("\(correctCount) / \(questions.count) correct (\(accuracy)%)")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(AppColor.brand)
            }

            Spacer()

            VStack(spacing: 10) {
                Button {
                    questions = QuizGenerator.generate(from: deck.activeFlashcards)
                    currentIndex = 0
                    selectedOptionID = nil
                    correctCount = 0
                    simpleExplanation = nil
                    sessionDone = false
                } label: {
                    Text("Play Again")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.onBrand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(AppColor.brand, in: Capsule())
                }

                Button {
                    dismiss()
                } label: {
                    Text("Back to deck")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: 520)
    }

    // MARK: - Actions

    private func select(_ option: QuizOption) {
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedOptionID = option.id
        }
        if option.isCorrect {
            correctCount += 1
            correctFeedbackTrigger += 1
        } else {
            wrongFeedbackTrigger += 1
        }

        if let q = currentQuestion,
           let card = deck.flashcards.first(where: { $0.id == q.cardID }) {
            ReviewService.record(
                correct: option.isCorrect,
                for: card,
                deck: deck,
                isPro: store.isPro,
                streakManager: streakManager
            )
        }
    }

    private func advance() {
        explainTask?.cancel()
        simpleExplanation = nil
        isExplaining = false
        withAnimation(.easeInOut(duration: 0.25)) {
            selectedOptionID = nil
            if currentIndex + 1 >= questions.count {
                sessionDone = true
            } else {
                currentIndex += 1
            }
        }
    }

    private func requestSimpleExplanation(for q: QuizQuestion) {
        isExplaining = true
        explainTask?.cancel()
        explainTask = Task { @MainActor in
            let result = await AIEngine.shared.explainSimply(
                question: q.question,
                answer: q.correctAnswer,
                existingExplanation: q.explanation
            )
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                simpleExplanation = result
                isExplaining = false
            }
        }
    }
}
