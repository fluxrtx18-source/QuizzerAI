import SwiftUI

// MARK: - Paywall Router

/// Routes paywall presentation to the correct A/B variant.
///
/// Drop-in replacement for `PaywallView(...)` everywhere in the app.
/// The experiment manager determines which variant the user sees.
///
/// Usage:
/// ```swift
/// .sheet(isPresented: $showPaywall) {
///     PaywallRouter { showPaywall = false }
/// }
/// ```
struct PaywallRouter: View {
    var onDismiss: () -> Void = {}
    var isOnboarding: Bool = false

    @Environment(ExperimentManager.self) private var experiment

    var body: some View {
        switch experiment.paywallVariant {
        case .control:
            PaywallView(onDismiss: onDismiss, isOnboarding: isOnboarding)
        case .compact:
            PaywallVariantB(onDismiss: onDismiss, isOnboarding: isOnboarding)
        }
    }
}
