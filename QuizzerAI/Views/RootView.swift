import SwiftUI

/// Top-level gate: shows OnboardingContainerView on first launch,
/// then MainTabView (Scan home + Decks + Profile).
/// Also owns the app-wide colour scheme preference so `.preferredColorScheme`
/// is applied at the highest possible level — covering both onboarding and main app.
struct RootView: View {
    @AppStorage(UserDefaultsKeys.onboardingComplete) private var onboardingComplete = false
    @AppStorage(UserDefaultsKeys.appearanceMode) private var appearanceModeRaw: Int = 0
    /// Observed so a theme change re-renders the whole hierarchy immediately.
    @AppStorage(UserDefaultsKeys.accentTheme) private var accentThemeRaw: Int = 0
    @Environment(WinBackManager.self) private var winBack

    @State private var showWinBackOffer = false

    private var preferredColorScheme: ColorScheme? {
        #if DEBUG
        if let forced = ScreenshotScreen.requestedColorScheme {
            return forced
        }
        #endif
        return AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme
    }

    var body: some View {
        ZStack {
            #if DEBUG
            if let screenshotScreen = ScreenshotScreen.current {
                ScreenshotShowcaseView(screen: screenshotScreen)
                    .onAppear {
                        if let theme = ScreenshotScreen.requestedTheme {
                            accentThemeRaw = theme
                        }
                    }
            } else if !onboardingComplete {
                OnboardingContainerView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
            #else
            if !onboardingComplete {
                OnboardingContainerView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
            #endif
        }
        .animation(.easeInOut(duration: 0.35), value: onboardingComplete)
        .tint(AppColor.brand)
        .id(accentThemeRaw)
        .preferredColorScheme(preferredColorScheme)
        .onChange(of: winBack.shouldShowWinBack) { _, shouldShow in
            if shouldShow && onboardingComplete {
                showWinBackOffer = true
            }
        }
        .sheet(isPresented: $showWinBackOffer) {
            WinBackOfferView { showWinBackOffer = false }
        }
    }
}
