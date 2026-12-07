import SwiftUI

/// Screen 6 — social proof.
/// Shows testimonials from students with matching personas to reduce risk perception.
/// Placed after pain points so the user sees "others like me succeeded" right before the solution.
struct SocialProofStepView: View {
    var onContinue: () -> Void

    @State private var appeared = false

    private let testimonials = SocialProofData.testimonials

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(UIColor.systemBackground).ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    Spacer().frame(height: 52)

                    // -- Headline --
                    VStack(spacing: 10) {
                        Text(SocialProofData.headline)
                            .font(.system(size: 26, weight: .black))
                            .foregroundStyle(AppColor.textPrimary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)

                        Text(SocialProofData.subtitle)
                            .font(.system(size: 15))
                            .foregroundStyle(AppColor.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 16)
                    .animation(.easeOut(duration: 0.4).delay(0.05), value: appeared)

                    Spacer().frame(height: 28)

                    // Stat badge removed — numeric rating claims without verified
                    // App Store data violate App Store Review Guideline 4.0 (misleading content).

                    Spacer().frame(height: 24)

                    // -- Testimonial cards --
                    VStack(spacing: 14) {
                        // enumerated() gives the stagger index for animation delay while
                        // id: \.element.id keys on each Testimonial's stable UUID —
                        // position-based id: \.offset would lose identity on reorder/insert.
                        ForEach(Array(testimonials.enumerated()), id: \.element.id) { idx, testimonial in
                            TestimonialCard(testimonial: testimonial)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared ? 0 : 18)
                                .animation(
                                    .easeOut(duration: 0.38).delay(0.2 + Double(idx) * 0.1),
                                    value: appeared
                                )
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer().frame(height: 120)
                }
            }
            .scrollIndicators(.hidden)

            // -- Fixed CTA --
            VStack(spacing: 0) {
                Divider().opacity(0.4)
                Button(action: onContinue) {
                    Text("Continue")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppColor.onBrand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppColor.brand, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .padding(.bottom, 20)
                .background(Color(UIColor.systemBackground))
            }
            .opacity(appeared ? 1 : 0)
            .animation(.easeOut(duration: 0.35).delay(0.5), value: appeared)
        }
        .onAppear { appeared = true }
    }
}

// MARK: - Testimonial Card

private struct TestimonialCard: View {
    let testimonial: Testimonial

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: avatar + name + persona
            HStack(spacing: 12) {
                // Initials avatar
                ZStack {
                    Circle()
                        .fill(AppColor.brand.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Text(testimonial.initials)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColor.brand)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(testimonial.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(testimonial.persona)
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.textMuted)
                }

                Spacer()

                // Stars
                HStack(spacing: 2) {
                    ForEach(0..<testimonial.stars, id: \.self) { _ in
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color(hex: "#FFD54F"))
                    }
                }
            }

            // Review text
            Text("\"\(testimonial.review)\"")
                .font(.system(size: 14))
                .foregroundStyle(AppColor.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(UIColor.systemBackground))
                .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(AppColor.separator, lineWidth: 1)
        )
    }
}

#Preview {
    SocialProofStepView(onContinue: {})
}
