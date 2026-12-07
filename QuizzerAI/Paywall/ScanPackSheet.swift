import SwiftUI
import os

// MARK: - Scan Pack Sheet

/// Presented when a free-tier user runs out of free scans but doesn't want
/// a full subscription. Offers one-time scan pack purchases as an alternative.
///
/// This acts as a "soft paywall" — instead of only showing the subscription
/// paywall when scans run out, we offer a lower-friction purchase option.
/// Users who aren't ready for $49.99/yr can spend $1.99 to keep going.
struct ScanPackSheet: View {
    var onDismiss: () -> Void = {}
    /// When `true`, includes a "See all Pro plans" link to the full paywall.
    var showProLink: Bool = true

    @Environment(StoreManager.self) private var store
    @Environment(ExperimentManager.self) private var experiment
    @State private var isPurchasing: ScanPack?
    @State private var purchaseError: IdentifiableError?
    @State private var showPaywall = false
    @State private var purchasedPack: ScanPack?
    /// Retains the auto-dismiss Task so it can be cancelled if the user taps X
    /// before the 1.2 s delay expires — prevents a double-dismiss call.
    @State private var dismissTask: Task<Void, Never>?
    @State private var showPendingAlert = false

    var body: some View {
        VStack(spacing: 0) {
            navBar
                .padding(.horizontal, 20)
                .padding(.top, 16)

            ScrollView {
                VStack(spacing: 24) {
                    header
                        .padding(.top, 12)

                    AppleIntelligenceStatusBanner(showsPurchaseNote: true)
                        .padding(.horizontal, 20)

                    // Pack cards
                    VStack(spacing: 14) {
                        ForEach(ScanPack.allCases) { pack in
                            packCard(pack)
                        }
                    }
                    .padding(.horizontal, 20)

                    // Comparison note
                    comparisonNote
                        .padding(.horizontal, 24)

                    // Pro upsell link
                    if showProLink {
                        proUpsellLink
                    }

                    // Legal disclosures — required by App Store Review for IAP screens.
                    // One-time purchase nature must be disclosed before the purchase button.
                    legalFooter
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color("CardBG").ignoresSafeArea())
        // item-driven alert — same pattern as PaywallView/PaywallVariantB/WinBackOfferView.
        // Binding(get:set:) allocated a new Binding on every body evaluation;
        // item-driven derives presence from the optional directly.
        .alertError("Purchase Error", item: $purchaseError) { _ in
            Button("OK", role: .cancel) { purchaseError = nil }
        }
        .sheet(isPresented: $showPaywall) {
            // ExperimentManager must be forwarded explicitly — sheets create a new
            // environment scope that does not inherit @Observable objects from the
            // presenting view. Missing this injection causes a fatal crash when
            // PaywallRouter (and its PaywallVariantB child) access the environment.
            PaywallRouter { showPaywall = false }
                .environment(experiment)
        }
        .alert("Purchase Pending", isPresented: $showPendingAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Your purchase is waiting for approval. You'll get your scans as soon as it's confirmed.")
        }
        .onChange(of: purchasedPack) { _, pack in
            if pack != nil {
                // Auto-dismiss after a brief moment so user sees the checkmark.
                // Stored so the X button can cancel this before it fires.
                dismissTask?.cancel()
                dismissTask = Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    guard !Task.isCancelled else { return }
                    onDismiss()
                }
            }
        }
    }

    // MARK: - Nav Bar

    private var navBar: some View {
        HStack {
            Spacer()
            Button(action: { dismissTask?.cancel(); dismissTask = nil; onDismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AppColor.brand.opacity(0.1))
                    .frame(width: 72, height: 72)
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
            }

            Text("Need more scans?")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)

            Text("Top up with a scan pack — no subscription required")
                .font(.system(size: 14))
                .foregroundStyle(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            if store.bonusScansRemaining > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "#10B981"))
                    Text("\(store.bonusScansRemaining) bonus scans remaining")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: "#10B981"))
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Pack Card

    private func packCard(_ pack: ScanPack) -> some View {
        Button {
            Task { await purchase(pack) }
        } label: {
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 14) {
                    // Emoji icon
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(AppColor.brand.opacity(0.08))
                            .frame(width: 52, height: 52)
                        Text(pack.emoji)
                            .font(.system(size: 24))
                    }

                    // Title + subtitle + per-scan price
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pack.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(AppColor.textPrimary)
                        Text(pack.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.textMuted)
                        Text(store.pricePerScan(for: pack))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppColor.brand.opacity(0.8))
                    }

                    Spacer()

                    // Price + buy button
                    VStack(spacing: 6) {
                        if isPurchasing == pack {
                            ProgressView()
                                .tint(AppColor.brand)
                                .frame(width: 80, height: 36)
                        } else if purchasedPack == pack && isPurchasing == nil {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(Color(hex: "#10B981"))
                                .frame(width: 80, height: 36)
                        } else {
                            Text(store.displayPrice(for: pack))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(AppColor.onBrand)
                                .frame(width: 80, height: 36)
                                .background(AppColor.brand, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color("CardBG"))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(AppColor.separator, lineWidth: 1.5)
                        )
                )
                .shadow(color: Color.black.opacity(0.04), radius: 4, y: 2)

                // Savings badge for large pack
                if let badge = pack.savingsBadge {
                    Text(badge)
                        .font(.system(size: 10, weight: .black))
                        .tracking(0.4)
                        .foregroundStyle(AppColor.onBrand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(hex: "#10B981"), in: Capsule())
                        .offset(x: -12, y: -8)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isPurchasing != nil || store.purchasesBlockedByAI)
        .accessibilityLabel("\(pack.title), \(store.displayPrice(for: pack))")
        .accessibilityHint("Purchase \(pack.scanCount) additional scans")
    }

    // MARK: - Comparison Note

    private var comparisonNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(AppColor.textMuted)
            Text("Scan packs never expire. Use them at your own pace.")
                .font(.system(size: 12))
                .foregroundStyle(AppColor.textMuted)
        }
    }

    // MARK: - Pro Upsell

    private var proUpsellLink: some View {
        Button {
            showPaywall = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.brand)
                Text("Or get unlimited scans with Pro")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(AppColor.brand.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Legal Footer

    /// One-time purchase disclosure + EULA/Privacy links.
    /// Required by App Store Review guideline 3.1.1 for consumable IAP screens.
    private var legalFooter: some View {
        VStack(spacing: 6) {
            Text("Scan packs are one-time purchases — no subscription required. Packs never expire and are non-refundable once used.")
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
                    Link("Privacy Policy", destination: privacyURL)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AppColor.brand)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Purchase Action

    @MainActor
    private func purchase(_ pack: ScanPack) async {
        isPurchasing = pack
        purchaseError = nil
        defer { isPurchasing = nil }

        do {
            let outcome = try await store.purchaseScanPack(pack)
            switch outcome {
            case .success:
                purchasedPack = pack
            case .pending:
                // Pending = Ask-to-Buy or parental approval — not an error.
                // Routing through the error alert labels it "Purchase Error" and
                // dismisses with a confusing message. Use a dedicated pending alert.
                showPendingAlert = true
            case .cancelled:
                break
            }
        } catch {
            purchaseError = IdentifiableError(message: error.localizedDescription)
            AppLog.store.warning("ScanPackSheet purchase error: \(error.localizedDescription, privacy: .public)")
        }
    }
}

#Preview {
    ScanPackSheet()
        .environment(StoreManager())
}
