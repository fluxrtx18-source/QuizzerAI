import SwiftUI
import StoreKit
import os

// MARK: - Paywall Variant B (Compact / Urgency-Driven)

/// Alternative paywall layout for A/B testing against the control (`PaywallView`).
///
/// **Design philosophy:** Shorter, more direct, urgency-oriented.
/// - Social proof stats at top ("10,000+ students")
/// - Feature checklist instead of timeline
/// - Single highlighted plan (yearly) with trial emphasis
/// - Compact plan switcher (segmented-style)
/// - Stronger color contrast on CTA
///
/// This variant tests whether a shorter, more conversion-focused layout
/// outperforms the explanatory timeline approach in the control.
struct PaywallVariantB: View {
    var onDismiss: () -> Void = {}
    var isOnboarding: Bool = false

    @Environment(StoreManager.self) private var store
    @Environment(ExperimentManager.self) private var experiment

    @State private var selectedPlan: ProPlan = .yearly
    @State private var isPurchasing = false
    @State private var purchaseError: IdentifiableError?
    @State private var showPendingAlert = false

    /// Typed model for the feature checklist rows.
    ///
    /// `id` is computed from `text` — all feature strings are unique within the list,
    /// giving `ForEach` a stable identity without allocating UUIDs on every render.
    private struct Feature: Identifiable {
        var id: String { text }
        let icon: String
        let text: String
    }

    private let features: [Feature] = [
        Feature(icon: "infinity",                    text: "Unlimited flashcard scans"),
        Feature(icon: "brain.head.profile.fill",     text: "Smart spaced repetition"),
        Feature(icon: "lock.shield.fill",            text: "100% on-device AI — no cloud"),
        Feature(icon: "camera.fill",                 text: "Multi-page batch scanning"),
        Feature(icon: "chart.line.uptrend.xyaxis",   text: "Study streak tracking")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                navBar
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                AppleIntelligenceStatusBanner(showsPurchaseNote: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                socialProof
                    .padding(.top, 16)
                    .padding(.bottom, 20)

                headlineB
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)

                featureChecklist
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)

                planSwitcher
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)

                ctaButtonB
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)

                autoRenewalNoticeB
                    .padding(.bottom, 12)

                footnoteB
                    .padding(.bottom, isOnboarding ? 8 : 40)

                if isOnboarding {
                    freeEscapeButtonB
                        .padding(.bottom, 40)
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(Color("CardBG").ignoresSafeArea())
        .onAppear {
            // trackImpression() is idempotent within a session — ExperimentManager
            // guards against double-counting from sheet dismiss/re-present.
            experiment.trackImpression()
        }
        // item-driven .alert — matches the pattern used across the rest of the app;
        // avoids the manual Binding(get:set:) which can double-fire on sheet dismiss.
        .alertError("Purchase Error", item: $purchaseError) { _ in
            Button("OK", role: .cancel) { purchaseError = nil }
        }
        .alert("Purchase Pending", isPresented: $showPendingAlert) {
            Button("OK") { onDismiss() }
        } message: {
            Text("Your purchase is waiting for approval. You'll get access as soon as it's confirmed.")
        }
    }

    // MARK: - Nav Bar

    private var navBar: some View {
        HStack {
            if !isOnboarding {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
            Spacer()
        }
    }

    // MARK: - Social Proof

    private var socialProof: some View {
        HStack(spacing: 16) {
            proofPill(icon: "person.2.fill", text: experiment.socialProofStudents)
            proofPill(icon: "star.fill", text: experiment.socialProofRating)
        }
    }

    private func proofPill(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.brand)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(AppColor.brand.opacity(0.08), in: Capsule())
    }

    // MARK: - Headline

    private var headlineB: some View {
        VStack(spacing: 8) {
            Text("Unlock your full\nstudy potential")
                .font(.system(size: 28, weight: .black))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)

            if store.yearlyTrialAvailable {
                // yearlyTrialLabel reads the actual period from the SK2
                // introductory offer — stays accurate if the trial is changed
                // from 7 days to 14 days or 1 month in App Store Connect.
                Text("Start with \(store.yearlyTrialLabel ?? "7 days") free")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: "#10B981"))
            }
        }
    }

    // MARK: - Feature Checklist

    private var featureChecklist: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(features) { feature in
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(AppColor.brand.opacity(0.1))
                            .frame(width: 32, height: 32)
                        Image(systemName: feature.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppColor.brand)
                    }
                    Text(feature.text)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AppColor.textPrimary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Plan Switcher (Compact Segmented Style)

    private var planSwitcher: some View {
        VStack(spacing: 12) {
            // Segmented control for plan selection
            HStack(spacing: 0) {
                ForEach([ProPlan.yearly, .weekly, .lifetime], id: \.self) { plan in
                    planTab(plan)
                }
            }
            .background(AppColor.separator.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))

            // Price detail for selected plan
            selectedPlanDetail
        }
    }

    private func planTab(_ plan: ProPlan) -> some View {
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                selectedPlan = plan
            }
        } label: {
            VStack(spacing: 2) {
                Text(planTabTitle(plan))
                    .font(.system(size: 13, weight: selectedPlan == plan ? .bold : .medium))
                if let badge = store.savingsBadge(for: plan), selectedPlan == plan {
                    Text(badge)
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(Color(hex: "#10B981"))
                }
            }
            .foregroundStyle(selectedPlan == plan ? AppColor.brand : AppColor.textMuted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                selectedPlan == plan
                    ? AnyShapeStyle(Color("CardBG"))
                    : AnyShapeStyle(Color.clear),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                if selectedPlan == plan {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(AppColor.brand, lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func planTabTitle(_ plan: ProPlan) -> String {
        switch plan {
        case .yearly: "Yearly"
        case .weekly: "Weekly"
        case .lifetime: "Lifetime"
        }
    }

    private var selectedPlanDetail: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(store.subtitle(for: selectedPlan))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                if selectedPlan != .lifetime {
                    Text(store.weeklyEquivalentPrice(for: selectedPlan))
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.textMuted)
                }
            }
            Spacer()
            if selectedPlan == .yearly, let badge = store.savingsBadge(for: .yearly) {
                Text(badge)
                    .font(.system(size: 11, weight: .black))
                    .tracking(0.4)
                    .foregroundStyle(AppColor.onBrand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppColor.brand, in: Capsule())
            }
        }
        .padding(14)
        .background(AppColor.brand.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - CTA Button

    private var showTrialCTA: Bool {
        selectedPlan == .yearly && store.yearlyTrialAvailable
    }

    private var ctaButtonB: some View {
        Button {
            // Guard synchronously before spawning the Task — same double-tap race
            // prevention as PaywallView.ctaButton. isPurchasing is set here on the
            // main actor (synchronous) so a second tap within the same run-loop turn
            // is rejected before the async function even starts executing.
            guard !isPurchasing, store.productsReady else { return }
            isPurchasing = true
            Task { await purchase() }
        } label: {
            ZStack {
                if isPurchasing || !store.productsReady {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                } else {
                    VStack(spacing: 2) {
                        Text(showTrialCTA ? "Start 7-Day Free Trial" : (selectedPlan == .lifetime ? "Get Lifetime Access" : "Continue"))
                            .font(.system(size: 17, weight: .bold))
                        if showTrialCTA {
                            Text("then \(store.displayPrice(for: .yearly))/year · cancel anytime")
                                .font(.system(size: 12))
                                .opacity(0.85)
                        } else if selectedPlan == .lifetime {
                            Text("\(store.displayPrice(for: .lifetime)) one-time · no subscription")
                                .font(.system(size: 12))
                                .opacity(0.85)
                        }
                    }
                    .foregroundStyle(AppColor.onBrand)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                LinearGradient(
                    colors: showTrialCTA
                        ? [Color(hex: "#10B981"), Color(hex: "#059669")]
                        : [AppColor.brand, AppColor.brand.opacity(0.85)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .shadow(color: (showTrialCTA ? Color(hex: "#10B981") : AppColor.brand).opacity(0.3), radius: 12, y: 6)
        }
        .disabled(isPurchasing || !store.productsReady || store.purchasesBlockedByAI)
        .scaleEffect((isPurchasing || !store.productsReady) ? 0.97 : 1)
        .animation(.easeInOut(duration: 0.15), value: isPurchasing)
        .animation(.easeInOut(duration: 0.15), value: store.productsReady)
    }

    // MARK: - Auto-Renewal Notice

    private var autoRenewalNoticeB: some View {
        VStack(spacing: 6) {
            Text(selectedPlan == .lifetime
                 ? "One-time purchase. No subscription, no recurring charges."
                 : "Subscription auto-renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in Settings › [Your Name] › Subscriptions.")
                .font(.caption2)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)

            HStack(spacing: 4) {
                if let termsURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/terms") {
                    Link("Terms of Use (EULA)", destination: termsURL)
                }
                Text("·")
                    .foregroundStyle(AppColor.textMuted)
                if let privacyURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/privacy") {
                    Link("Privacy", destination: privacyURL)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AppColor.brand)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Footnote

    private var footnoteB: some View {
        Button {
            Task { await restorePurchases() }
        } label: {
            Text("Restore Purchases")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppColor.brand)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Free Escape

    private var freeEscapeButtonB: some View {
        Button(action: onDismiss) {
            Text("Continue with free plan")
                .font(.system(size: 14))
                .foregroundStyle(AppColor.textMuted)
                .underline()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: - Purchase

    @MainActor
    private func purchase() async {
        isPurchasing = true
        purchaseError = nil
        defer { isPurchasing = false }

        do {
            let outcome = try await store.purchase(selectedPlan)
            switch outcome {
            case .success:
                experiment.trackConversion()
                onDismiss()
            case .pending:
                // Ask-to-buy or parental approval — inform the user before dismissing.
                showPendingAlert = true
            case .cancelled:
                break
            }
        } catch {
            purchaseError = IdentifiableError(message: error.localizedDescription)
            AppLog.store.warning("PaywallVariantB purchase error: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Restore

    @MainActor
    private func restorePurchases() async {
        isPurchasing = true
        defer { isPurchasing = false }
        await store.restorePurchases()
        if store.isPro {
            experiment.trackConversion()
            onDismiss()
        } else if let error = store.restoreError {
            purchaseError = IdentifiableError(message: error)
        }
    }
}

#Preview {
    PaywallVariantB()
        .environment(StoreManager())
        .environment(ExperimentManager())
}
