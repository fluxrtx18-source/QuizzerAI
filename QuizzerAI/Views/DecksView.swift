import SwiftUI
import SwiftData

// MARK: - Sheet enum

/// All sheets presented by `DecksView`, consolidated into a single `Identifiable`
/// enum so only one `.sheet(item:)` modifier is needed.
///
/// **Why a single enum matters:** SwiftUI evaluates multiple `.sheet(isPresented:)`
/// modifiers on the same view in overlay order and only reliably presents the
/// outermost matching one. If two Bool flags become `true` simultaneously (e.g. a
/// deep-link fires while a prior sheet is already open), the second presentation
/// is silently dropped. A single optional enum eliminates this race entirely —
/// exactly one case is active at a time and transitions are atomic.
private enum DecksActiveSheet: Identifiable {
    case addClass
    case paywall
    case scanPacks
    case cram(Deck)

    var id: String {
        switch self {
        case .addClass:        "addClass"
        case .paywall:         "paywall"
        case .scanPacks:       "scanPacks"
        case .cram(let deck):  "cram-\(deck.id.uuidString)"
        }
    }
}

// MARK: - View

/// The "Decks" tab — shows all Study Classes and lets the user create new ones.
/// Extracted from the original RootView so MainTabView can host it as a tab.
struct DecksView: View {
    @Query(sort: \StudyClass.createdAt, order: .reverse) private var classes: [StudyClass]
    @Query private var allDecks: [Deck]
    @Environment(\.modelContext) private var modelContext
    @Environment(StudyStreakManager.self) private var streakManager
    @Environment(StoreManager.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var activeSheet: DecksActiveSheet?
    @State private var selectedClass: StudyClass?
    @State private var newClassName = ""
    @State private var newClassSubject = ""
    @State private var createError: IdentifiableError?
    @State private var classToDelete: StudyClass?

    /// Total cards due for review across all decks.
    ///
    /// Cached in `@State` so the O(n) reduce over all decks' `isDue` filters runs
    /// only when `allDecks` changes (driven by SwiftData), not on every body evaluation.
    @State private var totalDueCount: Int = 0

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    ZStack(alignment: .bottom) {
                        Color("BG").ignoresSafeArea()
                        if classes.isEmpty {
                            emptyState
                        } else {
                            List(classes, selection: $selectedClass) { studyClass in
                                ClassRowCard(studyClass: studyClass)
                                    .tag(studyClass)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            classToDelete = studyClass
                                        } label: {
                                            Label("Delete Class", systemImage: "trash")
                                        }
                                    }
                            }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                        }
                        addButton
                    }
                    .navigationTitle("Study Classes")
                } detail: {
                    if let selected = selectedClass ?? classes.first {
                        NavigationStack {
                            ClassDetailView(studyClass: selected)
                        }
                    } else {
                        emptyState
                    }
                }
                .onChange(of: classes, initial: true) { _, updated in
                    if selectedClass == nil || !updated.contains(where: { $0.id == selectedClass?.id }) {
                        selectedClass = updated.first
                    }
                }
            } else {
                NavigationStack {
                    ZStack(alignment: .bottom) {
                        Color("BG").ignoresSafeArea()

                        Group {
                            if classes.isEmpty {
                                emptyState
                            } else {
                                classList
                            }
                        }

                        addButton
                    }
                    .navigationTitle("QuizzerAI")
                    .navigationBarTitleDisplayMode(.large)
                    .navigationDestination(for: StudyClass.self) { studyClass in
                        ClassDetailView(studyClass: studyClass)
                    }
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addClass:
                addClassSheet
            case .paywall:
                PaywallRouter { activeSheet = nil }
            case .scanPacks:
                ScanPackSheet { activeSheet = nil }
                    .presentationDetents([.medium, .large])
            case .cram(let deck):
                CramModeView(deck: deck)
            }
        }
        .alertError("Couldn't Save Class", item: $createError) { _ in
            Button("OK", role: .cancel) { createError = nil }
        }
        // iOS 26 removed .confirmationDialog(item:) — migrated to isPresented:presenting:.
        .confirmationDialog(
            "Delete Class",
            isPresented: Binding(get: { classToDelete != nil }, set: { if !$0 { classToDelete = nil } }),
            titleVisibility: .visible,
            presenting: classToDelete
        ) { studyClass in
            Button("Delete", role: .destructive) {
                modelContext.delete(studyClass)
                do { try modelContext.save() } catch { createError = IdentifiableError(message: error.localizedDescription) }
                classToDelete = nil
            }
            Button("Cancel", role: .cancel) { classToDelete = nil }
        } message: { studyClass in
            Text("This will permanently delete \"\(studyClass.name)\" and all its decks and flashcards.")
        }
        // totalDueCount via background fetchCount — replaces the O(D×C) in-memory
        // reduce that faulted in every deck's flashcards array to call dueCount.
        // The #Predicate maps to the composite index on (stateRawValue, nextReviewDate),
        // so SwiftData executes a single SQL COUNT(*) with no object hydration.
        // .task(id: allDecks) auto-cancels a superseded query when the deck list
        // changes, preventing a stale count from landing after a new one completes.
        .task(id: allDecks) {
            // modelContext.container: ModelContext exposes its owning container as a
            // property. `container` is Sendable; `modelContext` itself is not, so we
            // capture the container in a local before crossing the actor boundary.
            let container = modelContext.container
            let now        = Date.now
            let activeRaw  = ProcessingState.active.rawValue
            let distantPast = Date.distantPast
            let count = await Task.detached(priority: .utility) {
                let bgContext = ModelContext(container)
                let descriptor = FetchDescriptor<Flashcard>(
                    predicate: #Predicate<Flashcard> { card in
                        card.stateRawValue == activeRaw &&
                        (card.nextReviewDate ?? distantPast) <= now
                    }
                )
                return (try? bgContext.fetchCount(descriptor)) ?? 0
            }.value
            guard !Task.isCancelled else { return }
            totalDueCount = count
        }
    }

    // MARK: - Class List

    // MARK: - Streak Card

    @ViewBuilder
    private var streakCard: some View {
        let streak = streakManager.currentStreak
        if streak > 0 || streakManager.todayReviewCount > 0 {
            HStack(spacing: 16) {
                // Streak flame
                VStack(spacing: 2) {
                    Text("🔥")
                        .font(.system(size: 28))
                    Text("\(streak)")
                        .font(.system(size: 18, weight: .black, design: .monospaced))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(streak == 1 ? "day" : "days")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppColor.textMuted)
                }
                .frame(width: 56)

                // Daily progress ring
                VStack(alignment: .leading, spacing: 6) {
                    Text("Today's goal")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)

                    HStack(spacing: 10) {
                        // Progress bar
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(AppColor.separator)
                                Capsule()
                                    .fill(streakManager.goalReached ? Color(hex: "#10B981") : AppColor.brand)
                                    .frame(width: geo.size.width * streakManager.dailyProgress)
                                    .animation(.spring(response: 0.5), value: streakManager.dailyProgress)
                            }
                        }
                        .frame(height: 8)

                        Text("\(streakManager.todayReviewCount)/\(streakManager.dailyGoal)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(streakManager.goalReached ? Color(hex: "#10B981") : AppColor.brand)
                            .frame(width: 44, alignment: .trailing)
                    }

                    if streakManager.goalReached {
                        Text("Goal reached! 🎉")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(hex: "#10B981"))
                    }
                }
            }
            .padding(16)
            .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    // MARK: - Due Today Banner

    @ViewBuilder
    private var dueTodayBanner: some View {
        if totalDueCount > 0 {
            Button {
                if let deck = allDecks.first(where: { $0.dueCount > 0 }) {
                    activeSheet = .cram(deck)
                }
            } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(AppColor.brand.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(AppColor.brand)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(totalDueCount) cards due today")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Review now to keep your memory strong")
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.brand)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(AppColor.brand.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(AppColor.brand.opacity(0.15), lineWidth: 1)
                    )
            )
            } // label
            .buttonStyle(.plain)
        }
    }

    // MARK: - Upgrade Nudge

    /// Contextual upgrade prompt shown to free users who have engaged enough
    /// to understand the value (have due cards or used most free scans).
    ///
    /// Layout: a `VStack` container owns the card shell (background/overlay).
    /// The main "Upgrade" row and the optional "Buy scans" row are **sibling**
    /// `Button`s — not nested — so both are individually reachable via VoiceOver,
    /// keyboard navigation, and Switch Control. Nesting a `Button` inside another
    /// `Button`'s label causes the inner button's hit area to be absorbed by the
    /// outer one, making it unreachable to assistive technology.
    @ViewBuilder
    private var upgradeNudge: some View {
        if !store.isPro && (totalDueCount >= 5 || store.freeCardsRemaining <= 2) {
            VStack(spacing: 0) {
                // ── Primary row: tap anywhere → show paywall ─────────────────
                Button { activeSheet = .paywall } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [AppColor.brand, AppColor.brandEnd],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 40, height: 40)
                            Image(systemName: "crown.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppColor.onBrand)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            if store.freeCardsRemaining == 0 {
                                Text("You've used all free scans")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(AppColor.textPrimary)
                                Text("Upgrade to keep creating flashcards")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppColor.textMuted)
                            } else if totalDueCount >= 5 {
                                Text("You have \(totalDueCount) cards due")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(AppColor.textPrimary)
                                Text("Upgrade for smart scheduling that boosts recall")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppColor.textMuted)
                            } else {
                                Text("Only \(store.freeCardsRemaining) free scans left")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(AppColor.textPrimary)
                                Text("Upgrade for unlimited scans + smart review")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppColor.textMuted)
                            }
                        }

                        Spacer()

                        // Visual "Upgrade" pill — the parent Button handles the tap;
                        // this is decorative chrome, not an interactive element.
                        Text("Upgrade")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(AppColor.onBrand)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(AppColor.brand, in: Capsule())
                    }
                    .padding(14)
                }
                .buttonStyle(.plain)

                // ── Secondary row: sibling Button, not nested ─────────────────
                // Lives outside the Upgrade button label so VoiceOver treats it
                // as a distinct interactive element with its own activation area.
                if store.freeCardsRemaining <= 2 {
                    Button { activeSheet = .scanPacks } label: {
                        Text("Buy scans")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppColor.brand)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color("CardBG"))
                    .shadow(color: AppColor.brand.opacity(0.1), radius: 8, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(AppColor.brand.opacity(0.2), lineWidth: 1)
            )
        }
    }

    private var classList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                streakCard
                dueTodayBanner
                upgradeNudge

                ForEach(classes) { studyClass in
                    NavigationLink(value: studyClass) {
                        ClassRowCard(studyClass: studyClass)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            classToDelete = studyClass
                        } label: {
                            Label("Delete Class", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppColor.brand.opacity(0.5))
            Text("No classes yet")
                .font(.title3.weight(.semibold))
            Text("Tap + to create your first class and start scanning.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Add Button

    private var addButton: some View {
        Button {
            activeSheet = .addClass
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.callout.weight(.bold))
                Text("New Class")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 28)
            .frame(height: 52)
            .background(AppColor.brand, in: Capsule())
            .foregroundStyle(AppColor.onBrand)
            .shadow(color: AppColor.brand.opacity(0.4), radius: 12, y: 4)
        }
        .padding(.bottom, 32)
    }

    // MARK: - Add Class Sheet

    private var addClassSheet: some View {
        NavigationStack {
            Form {
                Section("Class Details") {
                    TextField("Class name", text: $newClassName)
                    TextField("Subject (optional)", text: $newClassSubject)
                }
            }
            .navigationTitle("New Class")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { createClass() }
                        .disabled(newClassName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func createClass() {
        let newClass = StudyClass(
            name: newClassName.trimmingCharacters(in: .whitespaces),
            subject: newClassSubject.trimmingCharacters(in: .whitespaces)
        )
        modelContext.insert(newClass)
        do {
            try modelContext.save()
            newClassName = ""
            newClassSubject = ""
            activeSheet = nil
        } catch {
            createError = IdentifiableError(message: error.localizedDescription)
        }
    }
}

// MARK: - Class Row Card

struct ClassRowCard: View {
    let studyClass: StudyClass

    var body: some View {
        let total = studyClass.totalCount

        HStack(spacing: 16) {
            Circle()
                .fill(Color(hex: studyClass.colorHex))
                .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 3) {
                Text(studyClass.name)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                if !studyClass.subject.isEmpty {
                    Text(studyClass.subject)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(total)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppColor.brand)
                Text("cards")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 16))
    }
}
