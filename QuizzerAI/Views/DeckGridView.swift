import SwiftUI
import SwiftData

// MARK: - Sheet Destination

/// Single enum drives the one `.sheet(item:)` modifier on DeckGridView.
/// Four separate Bool/optional @State sheet flags previously caused a race:
/// SwiftUI silently drops a sheet when two flags flip within the same run loop
/// (only the last one wins). An Identifiable enum + single modifier eliminates that.
private enum DeckGridActiveSheet: Identifiable {
    case scanner
    case paywall
    case swipeQueue(Flashcard)
    case cramMode
    case quizMode
    case editCard(Flashcard)
    case newManualCard

    var id: String {
        switch self {
        case .scanner:              return "scanner"
        case .paywall:              return "paywall"
        case .swipeQueue(let card): return "swipeQueue-\(card.id.uuidString)"
        case .cramMode:             return "cramMode"
        case .quizMode:             return "quizMode"
        case .editCard(let card):   return "editCard-\(card.id.uuidString)"
        case .newManualCard:        return "newManualCard"
        }
    }
}

// MARK: - Card Filter

enum DeckCardFilter: String, CaseIterable, Identifiable {
    case all, pending, hard, mastered

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .all:      "All"
        case .pending:  "Pending"
        case .hard:     "Hard"
        case .mastered: "Mastered"
        }
    }

    func matches(_ card: Flashcard) -> Bool {
        switch self {
        case .all:      true
        case .pending:  card.state == .pending || card.state == .failed
        case .hard:     (card.difficulty ?? 0) >= 4
        case .mastered: card.state == .active && card.reviewCount >= 2
        }
    }
}

struct DeckGridView: View {
    let deck: Deck
    @Environment(\.modelContext) private var modelContext
    @Environment(StoreManager.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var scanError: IdentifiableError?
    @State private var recentlySaved = 0
    @State private var showSaveToast = false
    /// Retained so rapid scans cancel the previous 2.5 s dismissal before spawning a
    /// new one. Without this, N scans spawn N concurrent Tasks that all call
    /// `showSaveToast = false` at different offsets, causing the toast to flicker or
    /// vanish early. The last scan's Task always wins once older ones are cancelled.
    @State private var toastTask: Task<Void, Never>?

    @State private var sortedCards: [Flashcard] = []
    @State private var searchText: String = ""
    @State private var selectedFilter: DeckCardFilter = .all
    @State private var activeSheet: DeckGridActiveSheet?
    @State private var cardToDelete: Flashcard?
    @State private var deleteError: IdentifiableError?
    /// Cached counts — updated once per @Query change via `.onChange`, not on every
    /// body evaluation. Each of deck.pendingCount / activeCount / progressFraction
    /// issues a separate O(n) filter pass; caching here reduces 5+ passes per render
    /// to a single pass per model mutation.
    @State private var cachedPendingCount: Int = 0
    @State private var cachedActiveCount: Int = 0
    @State private var cachedTotalCount: Int = 0
    @State private var cachedMastery: DeckMasteryStats = DeckMasteryStats(newCount: 0, learningCount: 0, masteredCount: 0)

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 210 : 104), spacing: 12)]
    }

    private var filteredCards: [Flashcard] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return sortedCards.filter { card in
            guard selectedFilter.matches(card) else { return false }
            guard !query.isEmpty else { return true }
            return (card.question?.localizedCaseInsensitiveContains(query) ?? false)
                || (card.answer?.localizedCaseInsensitiveContains(query) ?? false)
                || (card.explanation?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color("BG").ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    deckHeader
                    if cachedTotalCount > 0 {
                        filterStrip
                    }
                    cardGrid
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 120)
            }

            bottomBar
        }
        .navigationTitle(deck.title)
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, prompt: "Search cards")
        .sensoryFeedback(.selection, trigger: selectedFilter)
        .toolbar { toolbarContent }
        // Single sheet modifier driven by DeckGridActiveSheet avoids the SwiftUI
        // race where two Bool flags flipping in the same run loop cause only the
        // last sheet to be presented. The Identifiable enum gives SwiftUI a stable
        // id to differentiate sheets and eliminates the silent-drop behaviour.
        //
        // Note on .cramMode: `.sheet` is used instead of `.navigationDestination`
        // because DeckGridView can be pushed via NavigationLink OR presented as a
        // sheet from DecksView. When presented as a sheet it has no NavigationStack
        // ancestor, so navigationDestination silently no-ops. A sheet works in both.
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .scanner:
                DocumentScannerView(
                    deck: deck,
                    onComplete: { count in
                        recentlySaved = count
                        withAnimation { showSaveToast = true }
                        toastTask?.cancel()
                        toastTask = Task { @MainActor in
                            do {
                                try await Task.sleep(for: .seconds(2.5))
                            } catch {
                                // Task cancelled by a subsequent scan — the new task
                                // owns the dismiss; bail out to avoid a premature hide.
                                return
                            }
                            withAnimation { showSaveToast = false }
                        }
                    },
                    onLimitHit: {
                        activeSheet = .paywall
                    },
                    onError: { err in
                        scanError = IdentifiableError(message: err.localizedDescription)
                    }
                )
            case .paywall:
                PaywallRouter { activeSheet = nil }
            case .swipeQueue(let card):
                SwipeQueueView(deck: deck, startingCard: card)
            case .cramMode:
                CramModeView(deck: deck)
            case .quizMode:
                QuizModeView(deck: deck)
            case .editCard(let card):
                CardEditorSheet(mode: .edit(card))
            case .newManualCard:
                CardEditorSheet(mode: .create(deck))
            }
        }
        .alertError("Couldn't Save Scan", item: $scanError) { _ in
            Button("OK", role: .cancel) { scanError = nil }
        }
        .overlay(alignment: .top) {
            if showSaveToast {
                saveToast
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
            }
        }
        // iOS 26 removed .confirmationDialog(item:) — migrated to isPresented:presenting:
        // which decouples the Bool gate from the optional data, same pattern as alertError.
        .confirmationDialog(
            "Delete Flashcard",
            isPresented: Binding(get: { cardToDelete != nil }, set: { if !$0 { cardToDelete = nil } }),
            titleVisibility: .visible,
            presenting: cardToDelete
        ) { card in
            Button("Delete", role: .destructive) {
                modelContext.delete(card)
                do { try modelContext.save() } catch { deleteError = IdentifiableError(message: error.localizedDescription) }
                cardToDelete = nil
            }
            Button("Cancel", role: .cancel) { cardToDelete = nil }
        } message: { _ in
            Text("This will permanently delete this flashcard.")
        }
        .alertError("Couldn't Delete Card", item: $deleteError) { _ in
            Button("OK", role: .cancel) { deleteError = nil }
        }
        // Observe the full array (not just .count) so that card state transitions
        // (pending → active after AI processing) also trigger a cache refresh.
        // Observing .count alone meant the pendingBadge and progress bar stayed stale
        // after AIEngine finished — the view only updated when the count changed.
        // SwiftData invalidates the `deck.flashcards` value when any element's
        // observed property changes, so this correctly fires on state mutations too.
        .onChange(of: deck.flashcards, initial: true) { _, _ in
            sortedCards = deck.flashcards.sorted { $0.capturedAt < $1.capturedAt }
            // Single-pass via flashcardCounts — avoids 3 separate O(n) iterations.
            let counts = deck.flashcardCounts
            cachedTotalCount   = counts.total
            cachedPendingCount = counts.pending
            cachedActiveCount  = counts.active
            cachedMastery      = deck.masteryStats
        }
        .onDisappear {
            // Cancel any in-flight toast dismissal task so it does not retain the
            // view's state and fire `showSaveToast = false` after the view is gone.
            toastTask?.cancel()
        }
    }

    // MARK: - Subviews

    private var deckHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(cachedTotalCount) cards")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                pendingBadge
            }

            if cachedMastery.activeTotal > 0 {
                DeckMasteryBar(stats: cachedMastery)
            }
        }
    }

    @ViewBuilder
    private var pendingBadge: some View {
        let count = cachedPendingCount
        if count > 0 {
            Label("\(count) pending", systemImage: "clock.badge")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color("AccentAmber"))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color("AccentAmber").opacity(0.15), in: Capsule())
        }
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DeckCardFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? AppColor.onBrand : AppColor.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? AnyShapeStyle(AppColor.brand) : AnyShapeStyle(.ultraThinMaterial),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        isSelected ? Color.clear : AppColor.separator,
                                        lineWidth: 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var cardGrid: some View {
        let visibleCards = filteredCards
        if visibleCards.isEmpty, cachedTotalCount > 0 {
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .padding(.top, 32)
            } else {
                ContentUnavailableView(
                    "No matching cards",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Try a different filter or search term.")
                )
                .padding(.top, 32)
            }
        } else {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(visibleCards) { card in
                // Button (not onTapGesture) so VoiceOver and keyboard navigation
                // can activate each card cell. buttonStyle(.plain) preserves the
                // custom FlashcardThumbnail visual — no default button chrome.
                Button {
                    if card.state == .pending || card.state == .failed {
                        activeSheet = .swipeQueue(card)
                    } else {
                        activeSheet = .editCard(card)
                    }
                } label: {
                    FlashcardThumbnail(card: card)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        activeSheet = .editCard(card)
                    } label: {
                        Label("Edit Card", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        cardToDelete = card
                    } label: {
                        Label("Delete Card", systemImage: "trash")
                    }
                }
            }
        }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button {
                if store.canCreateCard {
                    activeSheet = .scanner
                } else {
                    activeSheet = .paywall
                }
            } label: {
                Label("Scan", systemImage: "camera.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 14))
            }
            .foregroundStyle(AppColor.brand)

            Button {
                activeSheet = .quizMode
            } label: {
                Label("Quiz", systemImage: "list.bullet.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 14))
            }
            .foregroundStyle(AppColor.textPrimary)
            .disabled(cachedActiveCount < 2)
            .opacity(cachedActiveCount < 2 ? 0.4 : 1)
            .accessibilityHint(cachedActiveCount < 2
                ? "Disabled — need at least 2 active cards for Quiz Mode"
                : "Starts a 4-choice quiz from this deck")

            Button {
                activeSheet = .cramMode
            } label: {
                Label("Cram", systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppColor.brand, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(AppColor.onBrand)
            }
            .disabled(cachedActiveCount == 0)
            .opacity(cachedActiveCount == 0 ? 0.4 : 1)
            .accessibilityHint(cachedActiveCount == 0
                ? "Disabled — scan and process at least one card first"
                : "Starts a flashcard study session for this deck")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
        .background(.ultraThinMaterial)
    }

    private var saveToast: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text("\(recentlySaved) page\(recentlySaved == 1 ? "" : "s") saved")
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    if store.canCreateCard { activeSheet = .scanner } else { activeSheet = .paywall }
                } label: {
                    Label("Scan Page", systemImage: "camera.viewfinder")
                }
                Button {
                    activeSheet = .newManualCard
                } label: {
                    Label("Add Manual Card", systemImage: "square.and.pencil")
                }
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Add flashcards")
            .accessibilityHint("Scan a page or create a manual flashcard")
        }
    }
}

// MARK: - Thumbnail Cell

struct FlashcardThumbnail: View {
    let card: Flashcard

    /// Decoded display image — nil until `loadDisplayImage()` resolves.
    /// Shows a placeholder until the async decode completes.
    @State private var renderedImage: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            photoView
            stateOverlay
        }
        .frame(height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(borderColor, lineWidth: 1.5)
        }
        // Provide state-aware label so VoiceOver users understand each cell without
        // needing to inspect the visual badge. The state overlay icons are purely
        // decorative from an accessibility standpoint — this label covers them.
        .accessibilityLabel(cellAccessibilityLabel)
        // Re-run whenever state transitions (e.g. pending → active after AIEngine
        // finishes). Active cards hit the in-memory thumbnail cache immediately so
        // the re-run cost on state change is negligible (~µs).
        .task(id: card.state) {
            await loadDisplayImage()
        }
    }

    // MARK: - Photo view

    @ViewBuilder
    private var photoView: some View {
        if let img = renderedImage {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
        } else {
            Color("CardBG")
                .overlay {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
        }
    }

    // MARK: - Async image load

    /// Loads the thumbnail for this grid cell without blocking the main actor.
    ///
    /// **Fast path** (active cards + already-decoded pending cards): returns from
    /// `NSCache` in microseconds. No UI stall.
    ///
    /// **Slow path** (pending card, first decode): dispatches JPEG decode + 200 pt
    /// scale to a background thread. The main actor remains free to render other
    /// cells during the 80–200 ms decode — eliminating the main-thread blocking
    /// that previously occurred when `card.thumbnailImage` was called synchronously
    /// in a grid with up to 9 concurrent pending cards (~720–1 800 ms total stall).
    @MainActor
    private func loadDisplayImage() async {
        // Fast path: in-memory cache hit (active cards with thumbnailData, or pending
        // cards whose rawPhotoData was decoded in a prior render pass).
        if let img = card.thumbnailImage {
            renderedImage = img
            return
        }
        // Slow path: pending card with no cached decode yet.
        // Capture rawPhotoData on the main actor before crossing to background.
        guard let data = card.rawPhotoData else { return }
        // Task.detached hops off the main actor without mixing GCD and Swift
        // concurrency. Priority .userInitiated matches the interactive grid scroll
        // context; the Task inherits the parent's cancellation token so abandoning
        // the cell (e.g. rapid scroll) stops the decode mid-flight.
        let scaled: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let full = UIImage(data: data) else { return nil as UIImage? }
            // Scale to 200 pt — prevents 5–15 MB full-res bitmaps from filling
            // 120 pt grid cells and caps the per-cell memory footprint at ~50 KB.
            return full.scaledDown(toWidth: 200)
        }.value
        // If the card state changed mid-decode (e.g. AIEngine finished and a new
        // task was started), discard the result rather than overwriting fresh data.
        guard !Task.isCancelled else { return }
        renderedImage = scaled
    }

    // MARK: - State overlay

    @ViewBuilder
    private var stateOverlay: some View {
        switch card.state {
        case .pending:
            // Shimmer-style loading badge
            HStack(spacing: 4) {
                Image(systemName: "clock.fill")
                    .font(.caption2)
                Text("Pending")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(AppColor.onBrand)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(8)

        case .active:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.title3)
                .padding(8)

        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color("AccentAmber"))
                .font(.title3)
                .padding(8)
        }
    }

    private var cellAccessibilityLabel: String {
        switch card.state {
        case .pending:
            return "Pending flashcard. Tap to start AI processing"
        case .active:
            if let q = card.question {
                return "Flashcard: \(q)"
            }
            return "Active flashcard"
        case .failed:
            return "Flashcard processing failed. Tap to retry"
        }
    }

    private var borderColor: Color {
        switch card.state {
        case .pending: return .clear
        case .active:  return .green.opacity(0.4)
        case .failed:  return Color("AccentAmber").opacity(0.6)
        }
    }
}
