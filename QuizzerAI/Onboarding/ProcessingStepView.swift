import SwiftUI

/// Screen 10 — processing moment.
/// Builds anticipation with a multi-step loading animation before revealing the value delivery.
/// Auto-advances after ~2.5 seconds. Purely psychological — makes the output feel earned.
struct ProcessingStepView: View {
    var onComplete: () -> Void

    @State private var currentStep = 0
    @State private var appeared = false

    private let steps = [
        "Analysing your answers...",
        "Building your study deck...",
        "Organising flashcards..."
    ]

    var body: some View {
        ZStack {
            Color(UIColor.systemBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                // -- Animated icon --
                ZStack {
                    // Outer pulse ring
                    Circle()
                        .fill(AppColor.brand.opacity(0.06))
                        .frame(width: 140, height: 140)
                        .scaleEffect(appeared ? 1.15 : 0.9)
                        .opacity(appeared ? 0.6 : 0)
                        .animation(
                            .easeInOut(duration: 1.2).repeatForever(autoreverses: true),
                            value: appeared
                        )

                    Circle()
                        .fill(AppColor.brand.opacity(0.10))
                        .frame(width: 100, height: 100)

                    // Deployment target is iOS 26 — .symbolEffect is unconditionally available.
                    Image(systemName: "sparkles")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(AppColor.brand)
                        .symbolEffect(.pulse.wholeSymbol, options: .repeating)
                }
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared ? 1 : 0.7)
                .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.1), value: appeared)

                Spacer().frame(height: 36)

                // -- Headline --
                Text("Preparing your deck...")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .opacity(appeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.35).delay(0.2), value: appeared)

                Spacer().frame(height: 20)

                // -- Step labels (animate in sequence) --
                VStack(spacing: 10) {
                    // steps.indices avoids allocating a heap Array on every render.
                    // Array(enumerated()) creates a new [(offset, element)] on each
                    // body evaluation — O(n) alloc that's unnecessary for a 3-item list
                    // but establishes the correct pattern for larger collections.
                    ForEach(steps.indices, id: \.self) { idx in
                        let step = steps[idx]
                        HStack(spacing: 10) {
                            if idx <= currentStep {
                                Image(systemName: idx < currentStep ? "checkmark.circle.fill" : "circle.dotted")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(idx < currentStep ? Color(hex: "#10B981") : AppColor.brand)
                                    .transition(.scale.combined(with: .opacity))
                            } else {
                                Image(systemName: "circle")
                                    .font(.system(size: 14))
                                    .foregroundStyle(AppColor.separator)
                            }

                            Text(step)
                                .font(.system(size: 14, weight: idx <= currentStep ? .medium : .regular))
                                .foregroundStyle(idx <= currentStep ? AppColor.textPrimary : AppColor.textMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 80)
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: currentStep)
                    }
                }

                Spacer()
            }
        }
        .task {
            appeared = true

            // Animate through steps, then auto-advance.
            // currentStep advances from 0 → steps.count so that every entry
            // eventually satisfies idx < currentStep (green checkmark). The
            // previous guard `if i < steps.count` prevented the final step
            // from ever completing visually.
            for i in 1...steps.count {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                withAnimation { currentStep = i }
            }

            // Brief pause after all steps complete, then advance
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            onComplete()
        }
    }
}

#Preview {
    ProcessingStepView(onComplete: {})
}
