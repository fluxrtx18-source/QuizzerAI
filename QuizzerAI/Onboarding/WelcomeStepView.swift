import SwiftUI

/// Step 1 — Pure Liquid Glass welcome featuring Nori, Apple Intelligence on-device badge,
/// 6-language pill strip, and a high-contrast primary CTA.
struct WelcomeStepView: View {
    var namespace: Namespace.ID
    var onGetStarted: () -> Void

    @State private var appeared = false

    private let languages = ["EN", "TR", "ES", "DE", "FR", "PT"]

    var body: some View {
        ZStack {
            Color("BG").ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 16)

                // On-device Apple Intelligence trust pill
                Label("100% On-Device Apple Intelligence", systemImage: "lock.shield.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlassCard(cornerRadius: 999)
                    .opacity(appeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.35).delay(0.05), value: appeared)

                Spacer().frame(height: 22)

                // Nori inside frosted Liquid Glass stage
                ZStack {
                    RoundedRectangle(cornerRadius: 42, style: .continuous)
                        .fill(.clear)
                        .frame(width: 184, height: 184)
                        .liquidGlassCard(cornerRadius: 42)

                    MascotView(size: 152)
                        .matchedGeometryEffect(id: "mascot", in: namespace)
                }
                .scaleEffect(appeared ? 1 : 0.72)
                .opacity(appeared ? 1 : 0)
                .animation(.spring(response: 0.55, dampingFraction: 0.74).delay(0.1), value: appeared)
                .accessibilityHidden(true)

                Spacer().frame(height: 28)

                Text("Stop re-reading.\nStart remembering.")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 14)
                    .animation(.easeOut(duration: 0.4).delay(0.22), value: appeared)

                Spacer().frame(height: 12)

                Text("Meet Nori. Point your camera at any note or textbook — get up to 5 flashcards offline in seconds.")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
                    .animation(.easeOut(duration: 0.4).delay(0.32), value: appeared)

                Spacer().frame(height: 18)

                // 6 Core On-Device AI Languages strip
                HStack(spacing: 6) {
                    ForEach(languages, id: \.self) { code in
                        Text(code)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppColor.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .liquidGlassCard(cornerRadius: 999)
                    }
                }
                .opacity(appeared ? 1 : 0)
                .animation(.easeOut(duration: 0.35).delay(0.38), value: appeared)

                Spacer()

                // High-contrast CTA with transparent free-tier sublabel
                Button(action: onGetStarted) {
                    VStack(spacing: 2) {
                        Text("See How It Works")
                            .font(.headline)
                        Text("5 free page scans · No account required")
                            .font(.caption)
                            .opacity(0.82)
                    }
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(AppColor.brand, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 18)
                .animation(.easeOut(duration: 0.4).delay(0.45), value: appeared)
            }
            .frame(maxWidth: 520)
        }
        .onAppear { appeared = true }
    }
}
