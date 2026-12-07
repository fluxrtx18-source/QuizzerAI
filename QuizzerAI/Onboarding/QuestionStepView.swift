import SwiftUI

/// Reusable questionnaire screen used for screens 3, 4, 5.
/// Shows mascot avatar + speech bubble, scrollable option list,
/// top progress bar, back arrow, and fixed "Continue" button.
struct QuestionStepView: View {
    var question: OnboardingQuestion
    var progress: Double       // kept for API compatibility; global bar now shows overall progress
    var showsReminderOptIn: Bool = false
    var onBack: () -> Void
    var onContinue: (String) -> Void  // passes selected option

    @Environment(ReminderManager.self) private var reminderManager
    @State private var selected: String?
    @State private var appeared = false
    @State private var reminderTask: Task<Void, Never>?

    init(
        question: OnboardingQuestion,
        progress: Double,
        initialSelection: String? = nil,
        showsReminderOptIn: Bool = false,
        onBack: @escaping () -> Void,
        onContinue: @escaping (String) -> Void
    ) {
        self.question = question
        self.progress = progress
        self.showsReminderOptIn = showsReminderOptIn
        self.onBack = onBack
        self.onContinue = onContinue
        self._selected = State(initialValue: initialSelection)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(UIColor.systemBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                // ── Top bar: back button ──────────────────────────
                topBar
                    .padding(.top, 16)
                    .padding(.horizontal, 24)

                Spacer().frame(height: 24)

                // ── Mascot header ──────────────────────────────────
                mascotHeader
                    .padding(.horizontal, 24)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : -10)
                    .animation(.easeOut(duration: 0.3).delay(0.05), value: appeared)

                Spacer().frame(height: 24)

                // ── Option list ────────────────────────────────────
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(question.options.indices, id: \.self) { idx in
                            let option = question.options[idx]
                            OptionCard(
                                text: option,
                                isSelected: selected == option
                            ) {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                    selected = option
                                }
                            }
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 14)
                            .animation(
                                .easeOut(duration: 0.3).delay(0.1 + Double(idx) * 0.04),
                                value: appeared
                            )
                        }

                        if showsReminderOptIn {
                            reminderOptInCard
                                .padding(.top, 6)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 110) // clear the fixed button
                }
                .scrollIndicators(.hidden)
            }

            // ── Fixed bottom CTA ───────────────────────────────────
            OnboardingCTABar("Continue", isEnabled: selected != nil) {
                if let sel = selected { onContinue(sel) }
            }
        }
        .onAppear { appeared = true }
        .onDisappear { reminderTask?.cancel() }
    }

    private var reminderOptInCard: some View {
        let reminder = Bindable(reminderManager)
        return HStack(spacing: 12) {
            Image(systemName: "bell.badge.fill")
                .font(.title3)
                .foregroundStyle(AppColor.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text("Daily Study Reminder · 20:00")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("2.5× higher 7-day retention with SM-2")
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer()
            Toggle("", isOn: reminder.isEnabled)
                .labelsHidden()
                .tint(AppColor.brand)
                .onChange(of: reminderManager.isEnabled) { _, enabled in
                    guard enabled else { return }
                    reminderTask?.cancel()
                    reminderTask = Task {
                        let granted = await reminderManager.requestPermission()
                        guard !Task.isCancelled else { return }
                        if !granted { reminderManager.isEnabled = false }
                    }
                }
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 18)
    }

    // MARK: - Top bar (back button only — global progress bar is in the container)

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
            }
            .frame(width: 32, height: 32)
            .accessibilityLabel("Go back")

            Spacer()
        }
    }

    // MARK: - Mascot header

    private var mascotHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            MascotView(size: 52, isAvatar: true)

            Text(question.speechBubble)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color(UIColor.secondarySystemBackground))
                        .shadow(color: .black.opacity(0.04), radius: 3, y: 2)
                )
                .overlay(alignment: .leading) {
                    BubbleTailLeft()
                        .fill(Color(UIColor.secondarySystemBackground))
                        .frame(width: 12, height: 10)
                        .offset(x: -10, y: 4)
                }
        }
    }
}

// MARK: - Option card

private struct OptionCard: View {
    let text: String
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                Text(text)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AppColor.brand : AppColor.textPrimary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppColor.brand)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 13)
                    .fill(isSelected ? AppColor.brand.opacity(0.07) : Color(UIColor.systemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(
                        isSelected ? AppColor.brand : AppColor.separator,
                        lineWidth: isSelected ? 1.8 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        // Strip the leading emoji so VoiceOver reads "Memorize lecture notes faster"
        // instead of "books emoji, Memorize lecture notes faster".
        .accessibilityLabel(text.strippingLeadingEmoji)
        // Convey toggle state — VoiceOver announces "selected" / "unselected"
        // without the user needing to reach the hidden checkmark icon.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// strippingLeadingEmoji lives in Utilities/StringExtension.swift

