import SwiftUI

struct MainTabView: View {
    @State private var selectedTab: AppTab = .scan

    var body: some View {
        TabView(selection: $selectedTab) {
            // ── Tab 1: Decks ──────────────────────────────────────
            Tab("Decks", systemImage: "rectangle.stack.fill", value: AppTab.decks) {
                DecksView()
            }

            // ── Tab 2: Scan (default, matches screenshot "Home") ──
            Tab("Scan", systemImage: "camera.fill", value: AppTab.scan) {
                // Pass the active-tab signal so ScanHomeView can pause the camera
                // when the user switches tabs. iOS 18's Tab API keeps all tab content
                // views in the hierarchy simultaneously — .onDisappear is never called
                // on a tab switch, so we drive isCameraActive via .onChange instead.
                ScanHomeView(isTabActive: selectedTab == .scan)
                    // We need the scan tab to show a black background beneath the tab bar
                    .toolbarBackground(Color.black, for: .tabBar)
                    .toolbarBackground(.visible, for: .tabBar)
            }

            // ── Tab 3: Profile ────────────────────────────────────
            Tab("Profile", systemImage: "person.crop.circle.fill", value: AppTab.profile) {
                ProfileView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(AppColor.brand)  // active tab icon color
    }
}

// MARK: - Tab Enum

enum AppTab: Hashable {
    case decks, scan, profile
}

