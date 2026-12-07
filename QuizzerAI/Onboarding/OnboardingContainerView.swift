import SwiftUI
import UIKit

/// Root onboarding container.
/// Owns the streamlined 5-step conversion flow (Welcome → Live Multi-Card Demo →
/// Study Goal → Camera Priming → Paywall) and writes `onboardingComplete = true`
/// when the user subscribes or chooses the 5 free page scans escape.
struct OnboardingContainerView: View {
    @AppStorage(UserDefaultsKeys.onboardingComplete) private var onboardingComplete = false

    // Persist step/goal/level via @AppStorage so OS low-memory kills during
    // onboarding restore the user to the correct screen rather than restarting
    // from .welcome. stepIndex stores the Int rawValue of OnboardingStep.
    @AppStorage(UserDefaultsKeys.onboardingStep) private var stepIndex: Int = OnboardingStep.welcome.rawValue

    /// Computed bridge between `stepIndex` (@AppStorage) and the typed enum.
    /// SwiftUI tracks `stepIndex` as a dependency when `body` reads `step`,
    /// so view updates fire correctly when `stepIndex` changes.
    private var step: OnboardingStep {
        get { OnboardingStep(rawValue: stepIndex) ?? .welcome }
        set { stepIndex = newValue.rawValue }
    }

    @AppStorage(UserDefaultsKeys.onboardingGoal)  private var selectedGoal: String = ""
    @AppStorage(UserDefaultsKeys.onboardingLevel) private var selectedLevel: String = ""
    @State private var selectedPainPoints: [String] = []
    @Namespace private var mascotNamespace

    /// Respects the system "Reduce Motion" accessibility setting.
    /// When true, slide transitions are replaced with cross-fades and animation
    /// durations are shortened to minimise vestibular discomfort.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Ordered 5-step high-conversion onboarding flow.
    private static let activeFlow: [OnboardingStep] = [
        .welcome, .appDemo, .goalQ, .cameraPermission, .paywall
    ]

    /// Overall progress through the 5-step onboarding (0…1). Welcome and paywall are excluded from the bar.
    private var overallProgress: Double {
        guard let idx = Self.activeFlow.firstIndex(of: step) else { return 0 }
        let total = Double(Self.activeFlow.count - 1)
        return min(Double(idx) / total, 1.0)
    }

    /// Whether the global progress bar should be visible for this step.
    private var showsGlobalProgress: Bool {
        step != .welcome && step != .paywall
    }

    var body: some View {
        ZStack(alignment: .top) {
            switch step {
            case .welcome:
                VStack(spacing: 0) {
                    AppleIntelligenceStatusBanner()
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                    WelcomeStepView(namespace: mascotNamespace) {
                        advance(to: .appDemo)
                    }
                }
                .transition(welcomeTransition)

            case .appDemo, .carousel, .processing, .valueDelivery:
                AppDemoStepView {
                    advance(to: .goalQ)
                }
                .transition(slideTransition)

            case .goalQ, .levelQ, .painPoints, .socialProof, .solution:
                QuestionStepView(
                    question: OnboardingQuestions.goal,
                    progress: 0.6,
                    initialSelection: selectedGoal.isEmpty ? nil : selectedGoal,
                    showsReminderOptIn: true,
                    onBack: { retreat(to: .appDemo) },
                    onContinue: { answer in
                        selectedGoal = answer
                        advance(to: .cameraPermission)
                    }
                )
                .transition(slideTransition)

            case .cameraPermission:
                CameraPermissionPrimingView {
                    advance(to: .paywall)
                }
                .transition(slideTransition)

            case .paywall:
                PaywallRouter(onDismiss: completeOnboarding, isOnboarding: true)
                    .transition(slideTransition)
            }

            // ── Global progress bar ───────────────────────────────
            if showsGlobalProgress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(AppColor.separator)
                        Capsule()
                            .fill(AppColor.brand)
                            .frame(width: geo.size.width * overallProgress)
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: step)
                .allowsHitTesting(false)
            }
        }
        // Animation is applied explicitly via withAnimation in advance()/retreat()
        // to give per-transition control over timing. An implicit .animation() here
        // would double-animate, causing visual rubber-banding.
    }

    // MARK: - Transitions

    private var welcomeTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity,
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private var slideTransition: AnyTransition {
        // Slide motion can trigger vestibular discomfort. When Reduce Motion is on,
        // replace the directional slide with a simple cross-fade so the step change
        // is still perceptible without any lateral movement.
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .move(edge: .trailing),
            removal: .move(edge: .leading)
        )
    }

    // MARK: - Navigation

    private func advance(to next: OnboardingStep) {
        // Reduce Motion: shorten the duration and drop to a simple ease — the
        // cross-fade in slideTransition already removes lateral movement, but a
        // shorter animation further reduces the sense of "flying through content".
        let animation: Animation = reduceMotion
            ? .easeInOut(duration: 0.15)
            : .easeInOut(duration: 0.38)
        withAnimation(animation) {
            // Mutate the @AppStorage stored property directly — Swift 6.3 marks
            // withAnimation closures @Sendable, which makes `self` immutable and
            // prevents mutation via the computed `step` setter. Assigning to
            // `stepIndex` bypasses the setter and has identical runtime behaviour.
            stepIndex = next.rawValue
        }
        // Notify VoiceOver that the screen content has fundamentally changed.
        // Without this, VoiceOver's focus cursor stays on the tapped CTA button
        // (now off-screen) and the user must manually swipe to reach new content.
        // `.screenChanged` with argument nil moves focus to the first accessible
        // element of the incoming step view.
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func retreat(to prev: OnboardingStep) {
        let animation: Animation = reduceMotion
            ? .easeInOut(duration: 0.15)
            : .easeInOut(duration: 0.32)
        withAnimation(animation) {
            stepIndex = prev.rawValue
        }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func completeOnboarding() {
        // Clear persisted onboarding progress so a re-install or fresh first-launch
        // on a new device doesn't resume mid-flow from a stale step.
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.onboardingStep)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.onboardingGoal)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.onboardingLevel)
        withAnimation(.easeOut(duration: 0.3)) {
            onboardingComplete = true
        }
    }
}

#Preview {
    OnboardingContainerView()
        .environment(StoreManager())
        .environment(ExperimentManager())
}
