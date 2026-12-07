import SwiftUI
import StoreKit
import os

// MARK: - Win-Back Offer View

/// Special paywall shown to lapsed subscribers with urgency messaging
/// and a direct re-subscribe CTA. Designed to maximize reactivation rate.
///
/// **Key differences from standard PaywallView:**
/// - Personalized "Welcome back" messaging
/// - Shows how many days since lapse
/// - Highlights what the user is missing (due cards, streak loss)
/// - Defaults to yearly plan with trial emphasis
/// - Stronger urgency/loss-aversion framing
struct WinBackOfferView: View {
    var onDismiss: () -> Void = {}

    @Environment(StoreManager.self) private var store
    @Environment(WinBackManager.self) private var winBack
    @Environment(ExperimentManager.self) private var experiment

    @State private var selectedPlan: ProPlan = .yearly
    @State private var isPurchasing = false
    @State private var purchaseError: IdentifiableError?
    @State private var showPendingAlert = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                navBar
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                AppleIntelligenceStatusBanner(showsPurchaseNote: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                welcomeBack
                    .padding(.top, 20)
                    .padding(.bottom, 24)

                whatYouMissed
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)

                offerCard
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)

                ctaButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                autoRenewalNotice
                    .padding(.bottom, 14)

                footnote
                    .padding(.bottom, 40)
            }
        }
        .scrollIndicators(.hidden)
        .background(Color("CardBG").ignoresSafeArea())
        .onAppear {
            winBack.markOfferShown()
        }
        // item-driven alert — avoids allocating a new Binding wrapper on every
        // body evaluation and is the canonical SwiftUI pattern for optional-driven alerts.
        .alertError("Purchase Error", item: $purchaseError) { _ in
            Button("OK", role: .cancel) { purchaseError = nil }
        }
        .alert("Approval Required", isPresented: $showPendingAlert) {
            // Dismiss the win-back sheet after acknowledging the pending state —
            // the user has initiated a purchase and will be notified separately.
            // Not calling onDismiss() here would leave the sheet open indefinitely.
            Button("OK", role: .cancel) { onDismiss() }
        } message: {
            Text("Your purchase is waiting for approval. You'll be notified once it's confirmed.")
        }
    }

    // MARK: - Nav Bar

    private var navBar: some View {
        HStack {
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
    }

    // MARK: - Welcome Back

    private var welcomeBack: some View {
        VStack(spacing: 12) {
            Text("👋")
                .font(.system(size: 48))

            Text("Welcome back!")
                .font(.system(size: 28, weight: .black))
                .foregroundStyle(AppColor.textPrimary)

            if winBack.daysSinceLapse > 0 {
                Text("It's been \(winBack.daysSinceLapse) days since your Pro access ended")
                    .font(.system(size: 14))
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        }
    }

    // MARK: - What You Missed

    private var whatYouMissed: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What you're missing")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)

            missedItem(
                icon: "brain.head.profile.fill",
                color: Color(hex: "#FF6B6B"),
                text: "Smart spaced repetition is paused"
            )
            missedItem(
                icon: "infinity",
                color: AppColor.brand,
                text: "Unlimited scans are locked"
            )
            missedItem(
                icon: "flame.fill",
                color: Color(hex: "#F59E0B"),
                text: "Your study streak may be at risk"
            )
            missedItem(
                icon: "chart.line.uptrend.xyaxis",
                color: Color(hex: "#10B981"),
                text: "Optimal review scheduling stopped"
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(hex: "#FF6B6B").opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color(hex: "#FF6B6B").opacity(0.15), lineWidth: 1)
                )
        )
    }

    private func missedItem(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppColor.textPrimary)
        }
    }

    // MARK: - Offer Card

    private var offerCard: some View {
        VStack(spacing: 16) {
            // Plan picker
            HStack(spacing: 10) {
                ForEach([ProPlan.yearly, .weekly], id: \.self) { plan in
                    offerPlanPill(plan)
                }
            }

            // Selected plan details
            VStack(spacing: 6) {
                Text(store.subtitle(for: selectedPlan))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)

                if selectedPlan == .yearly, store.yearlyTrialAvailable {
                    HStack(spacing: 6) {
                        Image(systemName: "gift.fill")
                            .font(.system(size: 12))
                        Text("Includes 7-day free trial")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: "#10B981"))
                }

                if let badge = store.savingsBadge(for: selectedPlan) {
                    Text(badge)
                        .font(.system(size: 11, weight: .black))
                        .tracking(0.4)
                        .foregroundStyle(AppColor.onBrand)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(AppColor.brand, in: Capsule())
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color("CardBG"))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(AppColor.brand, lineWidth: 2)
                )
        )
        .shadow(color: AppColor.brand.opacity(0.15), radius: 12, y: 4)
    }

    private func offerPlanPill(_ plan: ProPlan) -> some View {
        Button {
            withAnimation(.spring(response: 0.25)) { selectedPlan = plan }
        } label: {
            Text(plan == .yearly ? "Yearly" : "Weekly")
                .font(.system(size: 14, weight: selectedPlan == plan ? .bold : .medium))
                .foregroundStyle(selectedPlan == plan ? .white : AppColor.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    selectedPlan == plan
                        ? AnyShapeStyle(AppColor.brand)
                        : AnyShapeStyle(AppColor.separator.opacity(0.5)),
                    in: RoundedRectangle(cornerRadius: 10)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - CTA

    private var showTrialCTA: Bool {
        selectedPlan == .yearly && store.yearlyTrialAvailable
    }

    private var ctaButton: some View {
        Button {
            // Synchronous guard prevents double-tap race: `isPurchasing = true` inside
            // the async function isn't reached until the next run-loop turn. A second
            // rapid tap can enqueue a second purchase() call in that window.
            guard !isPurchasing, store.productsReady else { return }
            isPurchasing = true
            Task { await purchase() }
        } label: {
            ZStack {
                if isPurchasing || !store.productsReady {
                    ProgressView().tint(.white).scaleEffect(1.1)
                } else {
                    VStack(spacing: 2) {
                        Text(showTrialCTA ? "Restart Free Trial" : "Re-subscribe Now")
                            .font(.system(size: 17, weight: .bold))
                        Text(showTrialCTA
                             ? "7 days free, then \(store.displayPrice(for: .yearly))/year"
                             : "\(store.displayPrice(for: selectedPlan)) · Cancel anytime")
                            .font(.caption)
                            .opacity(0.85)
                    }
                    .foregroundStyle(AppColor.onBrand)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                LinearGradient(
                    colors: [AppColor.brand, Color(hex: "#10B981")],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .shadow(color: AppColor.brand.opacity(0.3), radius: 12, y: 6)
        }
        .disabled(isPurchasing || !store.productsReady || store.purchasesBlockedByAI)
        .scaleEffect((isPurchasing || !store.productsReady) ? 0.97 : 1)
        .animation(.easeInOut(duration: 0.15), value: isPurchasing)
        .animation(.easeInOut(duration: 0.15), value: store.productsReady)
    }

    // MARK: - Auto-Renewal (Apple §3.1.2c — must appear before CTA)

    private var autoRenewalNotice: some View {
        VStack(spacing: 6) {
            Text("Subscription auto-renews unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in Settings › [Your Name] › Subscriptions.")
                .font(.caption2)
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)

            HStack(spacing: 4) {
                if let termsURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/terms") {
                    Link("Terms of Use (EULA)", destination: termsURL)
                }
                Text("&")
                    .foregroundStyle(AppColor.textMuted)
                if let privacyURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/privacy") {
                    Link("Privacy Policy", destination: privacyURL)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AppColor.brand)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Footnote

    private var footnote: some View {
        VStack(spacing: 8) {
            Button {
                Task { await restore() }
            } label: {
                Text("Restore Purchases")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColor.brand)
            }

            HStack(spacing: 4) {
                if let url = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/terms") {
                    Link("Terms", destination: url)
                }
                Text("·").foregroundStyle(AppColor.textMuted)
                if let url = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/privacy") {
                    Link("Privacy", destination: url)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Actions

    @MainActor
    private func purchase() async {
        isPurchasing = true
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
            case .cancelled: break
            }
        } catch {
            purchaseError = IdentifiableError(message: error.localizedDescription)
        }
    }

    @MainActor
    private func restore() async {
        isPurchasing = true
        defer { isPurchasing = false }
        await store.restorePurchases()
        if store.isPro { onDismiss() }
        else if let err = store.restoreError { purchaseError = IdentifiableError(message: err) }
    }
}

#Preview {
    WinBackOfferView()
        .environment(StoreManager())
        .environment(WinBackManager())
        .environment(ExperimentManager())
}
