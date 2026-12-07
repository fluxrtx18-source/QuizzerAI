import SwiftUI
import StoreKit
import os

// MARK: - Timeline Item

struct TimelineItem {
    let icon: String
    let title: String
    let body: String
}

// MARK: - Paywall View

struct PaywallView: View {
    var onDismiss: () -> Void = {}
    /// When `true` (shown as last onboarding step), hides the back button and
    /// shows a "Start free — 5 page scans, no subscription" escape hatch below the CTA.
    var isOnboarding: Bool = false

    @Environment(StoreManager.self) private var store
    @Environment(ExperimentManager.self) private var experiment

    @State private var selectedPlan: ProPlan = .yearly
    @State private var isPurchasing = false
    @State private var purchaseError: IdentifiableError? = nil
    @State private var showPendingAlert = false

    private let timeline: [TimelineItem] = [
        TimelineItem(
            icon: "lock.open.fill",
            title: "Today",
            body: "Unlock unlimited AI flashcard creation from every page you scan"
        ),
        TimelineItem(
            icon: "cpu",
            title: "Instantly",
            body: "On-device AI processes every scan privately — no cloud, no waiting"
        ),
        TimelineItem(
            icon: "crown.fill",
            title: "Always",
            body: "Cancel anytime from your App Store subscription settings"
        )
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                navBar
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                AppleIntelligenceStatusBanner(showsPurchaseNote: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 12)

                // Free trial banner — only shown when entering from onboarding
                if isOnboarding {
                    freeTrialBanner
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                }

                headline
                    .padding(.horizontal, 24)
                    .padding(.top, isOnboarding ? 16 : 28)
                    .padding(.bottom, 36)

                timelineSection
                    .padding(.bottom, 36)

                planCards
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                autoRenewalNotice
                    .padding(.bottom, 14)

                ctaButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)

                footnote
                    .padding(.bottom, isOnboarding ? 8 : 40)

                // Escape hatch — lets user skip to main app with 5 free page scans
                if isOnboarding {
                    freeEscapeButton
                        .padding(.bottom, 40)
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(Color("CardBG").ignoresSafeArea())
        // item-driven .alert — consistent with HistorySheet/DecksView/DeckGridView patterns;
        // avoids the manual Binding(get:set:) which can double-fire on sheet dismiss.
        .alertError("Purchase Error", item: $purchaseError) { _ in
            Button("OK", role: .cancel) { purchaseError = nil }
        }
        .onAppear {
            // trackImpression() is idempotent within a session — ExperimentManager
            // guards against double-counting from sheet dismiss/re-present.
            experiment.trackImpression()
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
            // Back button hidden during onboarding — user has committed to this screen
            if !isOnboarding {
                Button(action: onDismiss) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Go back")
            }
            Spacer()
            if !isOnboarding {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
            }
        }
    }

    // MARK: - Free Trial Banner (onboarding only)

    private var freeTrialBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: store.yearlyTrialAvailable ? "clock.badge.checkmark.fill" : "gift.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColor.brand)
            // yearlyTrialLabel reads the actual trial duration from the SK2
            // introductory offer, so this string stays accurate if the trial
            // period is changed in App Store Connect (7 days → 14 days, etc.).
            // The "7 days" fallback only shows during the brief window before
            // products load — it is never persisted or shown in a screenshot.
            Text(store.yearlyTrialAvailable
                 ? "Try free for \(store.yearlyTrialLabel ?? "7 days") — cancel anytime, no charge"
                 : "5 free page scans included — no credit card needed")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppColor.brand)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppColor.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Free Escape Button (onboarding only)

    private var freeEscapeButton: some View {
        Button(action: onDismiss) {
            Text("Start free — 5 page scans, no subscription")
                .font(.system(size: 14))
                .foregroundStyle(AppColor.textMuted)
                .underline()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: - Headline

    private var headline: some View {
        // AttributedString avoids the Text-concatenation '+' that was deprecated in iOS 26.
        Text(headlineAttributed)
            .font(.system(size: 32, weight: .black))
            .foregroundStyle(AppColor.textPrimary)
            .lineSpacing(3)
    }

    private var headlineAttributed: AttributedString {
        var string = AttributedString("Study smarter\nwith QuizzerAI Pro")
        if let range = string.range(of: "QuizzerAI Pro") {
            string[range].foregroundColor = AppColor.brand
        }
        return string
    }

    // MARK: - Timeline

    private var timelineSection: some View {
        HStack(alignment: .top, spacing: 18) {
            // Purple gradient bar with icon badges
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(
                        LinearGradient(
                            colors: [
                                AppColor.brand,
                                AppColor.brand.opacity(0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 54)

                // Three icons evenly distributed in the bar
                VStack(spacing: 0) {
                    Spacer().frame(height: 16)
                    iconBadge(timeline[0].icon, opacity: 1.0)
                    Spacer()
                    iconBadge(timeline[1].icon, opacity: 0.80)
                    Spacer()
                    iconBadge(timeline[2].icon, opacity: 0.45)
                    Spacer().frame(height: 28)
                }
                .frame(width: 54)
            }
            .frame(width: 54, height: 260)

            // Text items aligned with icon positions
            VStack(alignment: .leading, spacing: 0) {
                timelineRow(item: timeline[0])
                Spacer()
                timelineRow(item: timeline[1])
                Spacer()
                timelineRow(item: timeline[2])
            }
            .frame(height: 260)
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 20)
    }

    private func iconBadge(_ symbol: String, opacity: Double) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.22 * opacity))
                .frame(width: 40, height: 40)
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(opacity))
        }
    }

    private func timelineRow(item: TimelineItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
            Text(item.body)
                .font(.system(size: 14))
                .foregroundStyle(AppColor.textMuted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Plan Cards

    private var planCards: some View {
        VStack(spacing: 14) {
            // Subscription plans (yearly + weekly)
            ForEach(ProPlan.subscriptionPlans) { plan in
                // Button wraps PlanCardView so VoiceOver and keyboard navigation can reach
                // plan selection. onTapGesture is invisible to assistive technology.
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        selectedPlan = plan
                    }
                } label: {
                    PlanCardView(
                        plan: plan,
                        subtitle: store.subtitle(for: plan),
                        pricePerWeek: store.weeklyEquivalentPrice(for: plan),
                        savingsBadge: store.savingsBadge(for: plan),
                        isSelected: selectedPlan == plan
                    )
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(plan.title), \(store.subtitle(for: plan)), \(store.weeklyEquivalentPrice(for: plan))")
                .accessibilityAddTraits(selectedPlan == plan ? .isSelected : [])
            }

            // Absolute savings callout
            if selectedPlan == .yearly {
                absoluteSavingsCallout
            }

            // Lifetime plan (separated with a divider)
            lifetimeDivider

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    selectedPlan = .lifetime
                }
            } label: {
                PlanCardView(
                    plan: .lifetime,
                    subtitle: store.subtitle(for: .lifetime),
                    pricePerWeek: store.weeklyEquivalentPrice(for: .lifetime),
                    savingsBadge: store.savingsBadge(for: .lifetime),
                    isSelected: selectedPlan == .lifetime
                )
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Unlimited Lifetime, \(store.subtitle(for: .lifetime))")
            .accessibilityAddTraits(selectedPlan == .lifetime ? .isSelected : [])
        }
    }

    private var absoluteSavingsCallout: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "#10B981"))
            // Amount is locale-correct (e.g. "£167" in GB, "$209" in US).
            // Falls back to a percentage description while products load.
            let label = store.absoluteYearlySavings().map { "Save \($0) per year vs. weekly" }
                        ?? "Save over 80% per year vs. weekly"
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: "#10B981"))
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    private var lifetimeDivider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(AppColor.separator).frame(height: 1)
            Text("or")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColor.textMuted)
            Rectangle().fill(AppColor.separator).frame(height: 1)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Auto-Renewal Notice (Apple §3.1.2c — must appear before CTA)

    private var autoRenewalNotice: some View {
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

    // MARK: - CTA Button

    /// Whether the currently selected plan offers a free trial.
    private var showTrialCTA: Bool {
        selectedPlan == .yearly && store.yearlyTrialAvailable
    }

    /// Primary label for the CTA button — derived from the selected plan and trial availability.
    private var ctaLabel: String {
        if showTrialCTA           { return "Start Free Trial" }
        if selectedPlan == .lifetime { return "Buy Lifetime Access" }
        return "Unlock QuizzerAI Pro"
    }

    private var ctaButton: some View {
        Button {
            // Guard synchronously before spawning the Task — the async function's
            // `isPurchasing = true` first line is not reached until the next run-loop
            // turn, leaving a race window where a second rapid tap can enqueue a
            // second purchase() call. Setting isPurchasing = true here (main actor,
            // synchronously) closes that window completely.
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
                        HStack(spacing: 8) {
                            Text(ctaLabel)
                                .font(.system(size: 17, weight: .bold))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 15, weight: .bold))
                        }
                        if selectedPlan == .lifetime {
                            Text("\(store.displayPrice(for: .lifetime)) · One-time purchase")
                                .font(.caption)
                                .opacity(0.8)
                        } else if showTrialCTA, let label = store.yearlyTrialLabel {
                            Text("\(label), then \(store.displayPrice(for: selectedPlan))/year")
                                .font(.caption)
                                .opacity(0.8)
                        } else {
                            Text("\(store.displayPrice(for: selectedPlan)) · Cancel anytime")
                                .font(.caption)
                                .opacity(0.8)
                        }
                    }
                    .foregroundStyle(AppColor.onBrand)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                showTrialCTA
                    ? AnyShapeStyle(LinearGradient(colors: [AppColor.brand, Color(hex: "#10B981")], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(AppColor.brand),
                in: RoundedRectangle(cornerRadius: 16)
            )
        }
        .disabled(isPurchasing || !store.productsReady || store.purchasesBlockedByAI)
        .scaleEffect((isPurchasing || !store.productsReady) ? 0.97 : 1)
        .animation(.easeInOut(duration: 0.15), value: isPurchasing)
        .animation(.easeInOut(duration: 0.15), value: store.productsReady)
        .animation(.easeInOut(duration: 0.2), value: selectedPlan)
        .accessibilityLabel("\(ctaLabel) for \(store.displayPrice(for: selectedPlan))")
        .accessibilityHint("Starts the purchase for the selected plan")
    }

    // MARK: - Footnote

    private var footnote: some View {
        VStack(spacing: 8) {
            Button {
                Task { await restorePurchases() }
            } label: {
                Text("Restore Purchases")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColor.brand)
            }

            HStack(spacing: 4) {
                if let termsURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/terms") {
                    Link("Terms of Use (EULA)", destination: termsURL)
                }
                Text("·")
                if let privacyURL = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/privacy") {
                    Link("Privacy Policy", destination: privacyURL)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity)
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
                break   // user backed out — spinner already reset by defer
            }
        } catch {
            purchaseError = IdentifiableError(message: error.localizedDescription)
            AppLog.store.warning("PaywallView purchase error: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Restore Purchases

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

// MARK: - Plan Card View

private struct PlanCardView: View {
    let plan: ProPlan
    let subtitle: String       // live from StoreManager (falls back to ProPlan.fallbackPrice)
    let pricePerWeek: String   // live from StoreManager
    let savingsBadge: String?  // live from StoreManager (computed from Product.price)
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .top) {
            // ── Card shell ─────────────────────────────────────────
            RoundedRectangle(cornerRadius: 16)
                .fill(Color("CardBG"))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            isSelected ? AppColor.brand : AppColor.separator,
                            lineWidth: isSelected ? 2 : 1.5
                        )
                }
                .shadow(
                    color: isSelected
                        ? AppColor.brand.opacity(0.18)
                        : Color.black.opacity(0.04),
                    radius: isSelected ? 14 : 4,
                    y: isSelected ? 6 : 2
                )

            // ── Card content ───────────────────────────────────────
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(plan.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
                Text(pricePerWeek)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            // Extra top padding only on yearly to make room for the overlapping badges
            .padding(.top, (savingsBadge != nil && isSelected) ? 10 : 0)
        }
        // Push the whole card down so the -16 offset badge isn't clipped
        .padding(.top, (savingsBadge != nil && isSelected) ? 16 : 0)
        .overlay(alignment: .top) {
            if let badge = savingsBadge, isSelected {
                overlappingBadges(badge: badge)
                    .offset(y: -1) // sit right on the border line
            }
        }
    }

    private func overlappingBadges(badge: String) -> some View {
        HStack(spacing: 0) {
            Spacer()

            // "SAVE 81%" pill — centered
            Text(badge)
                .font(.system(size: 11, weight: .black))
                .tracking(0.6)
                .foregroundStyle(AppColor.onBrand)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(AppColor.brand, in: Capsule())

            Spacer()

            // Purple checkmark circle — top-right corner
            Circle()
                .fill(AppColor.brand)
                .frame(width: 32, height: 32)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(AppColor.onBrand)
                }
                .padding(.trailing, 16)
        }
    }
}

#Preview {
    PaywallView()
        .environment(StoreManager())
        .environment(ExperimentManager())
}
