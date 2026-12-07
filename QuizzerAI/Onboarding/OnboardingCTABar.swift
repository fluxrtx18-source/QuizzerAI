import SwiftUI

/// Reusable fixed-bottom CTA bar shared across onboarding step views.
///
/// Renders a hairline divider above a full-width pill button. The button dims
/// to 50% opacity when `isEnabled` is false, giving a consistent disabled
/// appearance without requiring callers to re-implement the opacity logic.
///
/// ## Usage
/// ```swift
/// OnboardingCTABar("Continue", isEnabled: selected != nil) {
///     if let sel = selected { onContinue(sel) }
/// }
/// ```
///
/// ## Why extract?
/// The identical `VStack { Divider + Button }` pattern appeared in
/// QuestionStepView, PainPointsStepView, AppDemoStepView, and
/// ValueDeliveryStepView. A single component ensures consistent padding,
/// font, animation timing, and background — changes propagate everywhere
/// without hunting down each call site.
struct OnboardingCTABar: View {

    let title: String
    var isEnabled: Bool
    var action: () -> Void

    init(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.4)
            Button(action: action) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        isEnabled ? AppColor.brand : AppColor.brand.opacity(0.5),
                        in: Capsule()
                    )
            }
            .disabled(!isEnabled)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .padding(.bottom, 20)
            .background(Color(UIColor.systemBackground))
            // Smooth opacity transition when isEnabled flips (e.g. option selected)
            .animation(.easeInOut(duration: 0.2), value: isEnabled)
        }
    }
}

#Preview {
    VStack {
        Spacer()
        OnboardingCTABar("Continue", isEnabled: true) {}
        OnboardingCTABar("Continue", isEnabled: false) {}
    }
}
