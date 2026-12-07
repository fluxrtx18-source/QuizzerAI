import SwiftUI
import SwiftData
import StoreKit

// MARK: - Profile View

struct ProfileView: View {
    @Query private var decks: [Deck]
    @Query private var classes: [StudyClass]
    @Environment(\.modelContext) private var modelContext
    @Environment(StoreManager.self) private var store
    @Environment(StudyStreakManager.self) private var streakManager
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.openURL) private var openURL
    /// Uses the system-provided action that respects Apple's built-in prompt
    /// throttle (~3 prompts/year). Direct AppStore.requestReview(in:) bypasses it.
    @Environment(\.requestReview) private var requestReview
    @AppStorage(UserDefaultsKeys.appearanceMode) private var appearanceModeRaw: Int = 0
    @AppStorage(UserDefaultsKeys.accentTheme) private var accentThemeRaw: Int = 0
    @State private var showPaywall = false
    @State private var showHistory = false
    /// Stored so it can be cancelled when the view disappears — prevents a
    /// stale permission callback from re-enabling the toggle on a dismissed view.
    @State private var permissionTask: Task<Void, Never>?

    /// Cached card counts — rebuilt via `.onChange(of: decks, initial: true)` so the
    /// O(n) reduce runs only when the @Query result changes, not on every body evaluation.
    @State private var totalCards: Int = 0
    /// Cards the user has actually reviewed at least once (not just AI-processed).
    @State private var studiedCards: Int = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color("BG").ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        avatarHeader
                        premiumCard
                        subscriptionSection
                        ProfileStatsStrip(
                            deckCount: decks.count,
                            totalCards: totalCards,
                            studiedCards: studiedCards
                        )
                        activitySection
                        appearanceSection
                        remindersSection
                        supportSection
                        legalSection
                        versionFooter
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 48)
                }
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallRouter { showPaywall = false }
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet()
        }
        .onDisappear {
            permissionTask?.cancel()
            permissionTask = nil
        }
        // totalCards is a cheap O(n) reduce that's safe to run synchronously in the
        // view-update cycle — no I/O involved, just summing in-memory array counts.
        .onChange(of: decks, initial: true) { _, decks in
            totalCards = decks.reduce(0) { $0 + $1.flashcards.count }
        }
        // fetchCount issues a synchronous SQLite COUNT query. Running it inside
        // .onChange would execute it on the main thread during the SwiftUI update
        // cycle, stalling rendering for the query's duration (~1–5 ms per 1 000
        // cards). .task(id:) defers it to the next cooperative-thread slot — after
        // the view update commits — and auto-cancels when `decks` changes again,
        // preventing stale results from a superseded query racing to land.
        .task(id: decks) {
            // fetchCount issues a synchronous SQLite COUNT(*) query. Running it on
            // the @MainActor (where .task bodies execute) would stall rendering for
            // 1–5 ms per deck change. Instead, we create a throwaway ModelContext on
            // a background thread using the Sendable ModelContainer, perform the
            // query there, then hop back to the main actor to write the result.
            // The `decks` id ensures this task auto-cancels if the deck list changes
            // before the background query completes (preventing stale results landing).
            // modelContext.container is Sendable; modelContext itself is not, so
            // we capture the container in a local before the detached Task boundary.
            let container = modelContext.container
            let count = await Task.detached(priority: .utility) {
                let bgContext = ModelContext(container)
                let descriptor = FetchDescriptor<Flashcard>(
                    predicate: #Predicate { $0.reviewCount > 0 }
                )
                return (try? bgContext.fetchCount(descriptor)) ?? 0
            }.value
            guard !Task.isCancelled else { return }
            studiedCards = count
        }
        .sensoryFeedback(.selection, trigger: accentThemeRaw)
    }

    // MARK: - Avatar Header

    private var avatarHeader: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [AppColor.brand, AppColor.brandEnd],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 80, height: 80)
                Text("Q")
                    .font(.system(size: 34, weight: .black))
                    .foregroundStyle(AppColor.onBrand)
            }
            Text("QuizzerAI User")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(AppColor.textPrimary)
        }
        .padding(.top, 8)
    }

    // MARK: - Premium Card

    private var premiumCard: some View {
        Button { if !store.isPro { showPaywall = true } } label: {
            ZStack(alignment: .leading) {
                // Background gradient
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [AppColor.brand, AppColor.brandEnd],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .shadow(color: AppColor.brand.opacity(0.35), radius: 16, y: 6)

                // Decorative circles
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 130, height: 130)
                    .offset(x: 220, y: -30)
                Circle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 90, height: 90)
                    .offset(x: 270, y: 30)

                HStack(spacing: 14) {
                    // Crown icon
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 48, height: 48)
                        Image(systemName: "crown.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(AppColor.onBrand)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("QuizzerAI Premium")
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(AppColor.onBrand)
                        Text("Unlimited scans · On-device AI · Private")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.78))
                    }

                    Spacer()

                    if store.isPro {
                        VStack(alignment: .trailing, spacing: 2) {
                            Label("Active", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AppColor.brand)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AppColor.onBrand, in: Capsule())
                        }
                    } else {
                        Text("Upgrade")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppColor.brand)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(AppColor.onBrand, in: Capsule())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
            .frame(height: 84)
            .clipped()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.isPro ? "QuizzerAI Premium — Active" : "Upgrade to QuizzerAI Premium")
    }

    // MARK: - Subscription Section

    @ViewBuilder
    private var subscriptionSection: some View {
        if store.isPro {
            sectionCard(title: "Subscription") {
                VStack(spacing: 0) {
                    if let plan = store.activePlan {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(AppColor.brand)
                                    .frame(width: 32, height: 32)
                                Image(systemName: "crown.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.onBrand)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plan.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(AppColor.textPrimary)
                                if let exp = store.expirationDate, store.activePlan != .lifetime {
                                    Text("Renews \(exp, style: .date)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AppColor.textSecondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)

                        Divider().padding(.leading, 52)
                    }

                    profileRow(
                        icon: "gearshape.fill",
                        iconColor: .gray,
                        label: "Manage Subscription"
                    ) {
                        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                            openURL(url)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Activity Section

    private var activitySection: some View {
        sectionCard(title: "Activity") {
            profileRow(
                icon: "clock.arrow.circlepath",
                iconColor: AppColor.brand,
                label: "History"
            ) { showHistory = true }
        }
    }

    // MARK: - Appearance Section

    private var appearanceSection: some View {
        sectionCard(title: "Appearance") {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(AppColor.brand)
                            .frame(width: 32, height: 32)
                        Image(systemName: "paintbrush.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColor.onBrand)
                    }

                    Text("Theme")
                        .font(.system(size: 16))
                        .foregroundStyle(AppColor.textPrimary)

                    Spacer()

                    // 3-segment picker: Auto / Light / Dark
                    Picker("Theme", selection: $appearanceModeRaw) {
                        ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
                            Image(systemName: mode.icon)
                                .tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 120)
                    .accessibilityLabel("Select theme: \(AppearanceMode(rawValue: appearanceModeRaw)?.label ?? "Auto")")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider().padding(.leading, 16)

                // Accent theme picker — Pure Glass (default) + 3 colour themes.
                VStack(alignment: .leading, spacing: 10) {
                    Text("Accent")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppColor.textSecondary)
                    HStack(spacing: 10) {
                        ForEach(AppTheme.allCases) { theme in
                            Button {
                                withAnimation(.snappy) { accentThemeRaw = theme.rawValue }
                            } label: {
                                VStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(hex: theme.swatchHex))
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle().strokeBorder(
                                                accentThemeRaw == theme.rawValue ? AppColor.textPrimary : AppColor.separator,
                                                lineWidth: accentThemeRaw == theme.rawValue ? 2.5 : 1
                                            )
                                        )
                                    Text(theme.label)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AppColor.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(theme.label) accent")
                            .accessibilityAddTraits(accentThemeRaw == theme.rawValue ? .isSelected : [])
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
        }
    }

    // MARK: - Reminders Section

    private var remindersSection: some View {
        // Use Bindable(_:) initialiser syntax rather than the @Bindable property
        // wrapper. Inside a computed var, @Bindable reconstructs the wrapper on
        // every body evaluation, creating a new Bindable identity each render and
        // causing missed binding updates on rapid toggle interactions.
        // Bindable(_:) derives a stable binding from the @Observable object directly.
        let reminder = Bindable(reminderManager)
        return sectionCard(title: "Reminders") {
            VStack(spacing: 0) {
                // Toggle row
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(hex: "#FF6B6B"))
                            .frame(width: 32, height: 32)
                        Image(systemName: "bell.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColor.onBrand)
                    }

                    Text("Daily Reminder")
                        .font(.system(size: 16))
                        .foregroundStyle(AppColor.textPrimary)

                    Spacer()

                    Toggle("", isOn: reminder.isEnabled)
                        .labelsHidden()
                        .tint(AppColor.brand)
                        .onChange(of: reminderManager.isEnabled) { _, enabled in
                            if enabled {
                                permissionTask?.cancel()
                                permissionTask = Task {
                                    let granted = await reminderManager.requestPermission()
                                    // Guard cancellation AFTER the async await — if the view
                                    // dismissed while requestPermission() was in flight, writing
                                    // back to @Observable state on a deallocated manager crashes.
                                    guard !Task.isCancelled else { return }
                                    if !granted {
                                        reminderManager.isEnabled = false
                                    }
                                }
                            }
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                // Time picker (only shown when enabled)
                if reminderManager.isEnabled {
                    Divider().padding(.leading, 52)

                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.orange)
                                .frame(width: 32, height: 32)
                            Image(systemName: "clock.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppColor.onBrand)
                        }

                        Text("Remind at")
                            .font(.system(size: 16))
                            .foregroundStyle(AppColor.textPrimary)

                        Spacer()

                        DatePicker(
                            "",
                            selection: reminder.reminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Support Section

    private var supportSection: some View {
        sectionCard(title: "Support") {
            profileRow(
                icon: "questionmark.circle.fill",
                iconColor: .green,
                label: "FAQ"
            ) {
                if let url = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/faq") {
                    openURL(url)
                }
            }

            Divider().padding(.leading, 52)

            profileRow(
                icon: "star.fill",
                iconColor: .orange,
                label: "Rate QuizzerAI"
            ) {
                requestReview()
            }

            Divider().padding(.leading, 52)

            profileRow(
                icon: "envelope.fill",
                iconColor: .blue,
                label: "Contact Support"
            ) {
                if let url = URL(string: "mailto:support@quizzerai.app") {
                    openURL(url)
                }
            }
        }
    }

    // MARK: - Legal Section

    private var legalSection: some View {
        sectionCard(title: "Legal") {
            profileRow(
                icon: "doc.text.fill",
                iconColor: .blue,
                label: "Terms of Use"
            ) {
                if let url = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/terms") {
                    openURL(url)
                }
            }

            Divider().padding(.leading, 52)

            profileRow(
                icon: "hand.raised.fill",
                iconColor: Color(red: 0.345, green: 0.337, blue: 0.839),
                label: "Privacy Policy"
            ) {
                if let url = URL(string: "https://fluxrtx18-source.github.io/QuizzerAI/privacy") {
                    openURL(url)
                }
            }
        }
    }

    // MARK: - Footer

    private var versionFooter: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return Text("QuizzerAI v\(version) · Built with ♥ for students")
            .font(.system(size: 12))
            .foregroundStyle(AppColor.textTertiary)
            .multilineTextAlignment(.center)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func sectionCard(title: LocalizedStringKey, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .textCase(.uppercase)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.sectionTitle)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                rows()
            }
            .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func profileRow(
        icon: String,
        iconColor: Color,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(iconColor)
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppColor.onBrand)
                }

                Text(label)
                    .font(.system(size: 16))
                    .foregroundStyle(AppColor.textPrimary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.chevron)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

}

// MARK: - Profile Stats Strip

/// Displays deck / card / studied counts in a three-column strip.
///
/// Extracted from `ProfileView` so SwiftUI can diff the three Int inputs and
/// skip re-rendering the strip when its data hasn't changed — even if unrelated
/// `ProfileView` state (e.g. sheet flags) has.
private struct ProfileStatsStrip: View {
    let deckCount: Int
    let totalCards: Int
    let studiedCards: Int

    var body: some View {
        HStack(spacing: 0) {
            // decks.count is the number of flashcard decks (not StudyClass containers).
            statCell(value: "\(deckCount)", label: "Decks")
            statDivider
            statCell(value: "\(totalCards)", label: "Cards")
            statDivider
            statCell(value: "\(studiedCards)", label: "Studied")
        }
        .padding(.vertical, 18)
        .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 16))
    }

    private func statCell(value: String, label: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .black, design: .monospaced))
                .foregroundStyle(AppColor.brand)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(AppColor.separator)
            .frame(width: 1, height: 36)
    }
}

#Preview {
    ProfileView()
        .modelContainer(for: [Deck.self, Flashcard.self], inMemory: true)
        .environment(StoreManager())
        // StudyStreakManager and ReminderManager are accessed via @Environment in body;
        // omitting them crashes the preview when those properties are first read.
        .environment(StudyStreakManager())
        .environment(ReminderManager())
}
