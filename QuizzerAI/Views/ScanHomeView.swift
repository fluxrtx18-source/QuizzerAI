import AVFoundation
import SwiftUI
import SwiftData
import PhotosUI
import os

// MARK: - Main View

struct ScanHomeView: View {

    // MARK: - Active sheet

    /// Single source-of-truth for sheet presentation. Replaces four separate
    /// Bool flags that caused undefined behaviour on iOS 16+ when two became
    /// true simultaneously (only the outermost .sheet modifier fired reliably).
    private enum ActiveSheet: Identifiable, Equatable {
        case scanner, history, paywall, scanPacks, scanReview

        var id: Self { self }
    }

    // MARK: - Properties

    /// Driven by `MainTabView.selectedTab == .scan`. When `false`, the camera
    /// session is paused to save battery. Defaults to `true` so the view works
    /// correctly when instantiated outside of a `TabView` (previews, tests).
    ///
    /// iOS 18's new `Tab` API keeps all tab content views in the hierarchy
    /// simultaneously, so `.onDisappear` is never called on a tab switch —
    /// we drive camera state from this binding instead.
    var isTabActive: Bool = true

    @Environment(\.modelContext) private var modelContext
    @Environment(StoreManager.self) private var store
    @Query(sort: \Deck.createdAt, order: .reverse) private var decks: [Deck]

    @State private var isFlashOn: Bool               = false
    @State private var activeSheet: ActiveSheet?     = nil
    @State private var showDeckPicker: Bool          = false
    @State private var targetDeck: Deck?             = nil
    @State private var galleryItem: PhotosPickerItem? = nil
    @State private var isCameraActive: Bool          = true
    @State private var scanError: IdentifiableError? = nil
    @State private var cameraAuthStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var detectedDocument: DocumentQuad? = nil
    @State private var isExtractingPreview: Bool     = false
    @State private var reviewCards: [Flashcard]      = []
    @State private var reviewDeckTitle: String       = ""

    private var isCameraDenied: Bool {
        cameraAuthStatus == .denied || cameraAuthStatus == .restricted
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Live viewfinder — best back camera with continuous AF/AE and
            // throttled live document rectangle detection.
            CameraPreviewView(
                torchOn: $isFlashOn,
                isActive: isCameraActive,
                onAuthorizationChanged: { status in
                    cameraAuthStatus = status
                },
                onDocumentDetected: { quad in
                    withAnimation(.easeOut(duration: 0.16)) {
                        detectedDocument = quad
                    }
                }
            )
            .ignoresSafeArea()

            // Live document edge highlight overlay (only when camera is active & authorized)
            if !isCameraDenied, let quad = detectedDocument {
                LiveDocumentOverlay(quad: quad)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                // ── Trial / promo banner ───────────────────────────
                trialBanner

                // ── Free-card counter (hidden for Pro users) ──────
                freeCardCounter

                // ── Top bar ───────────────────────────────────────
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                if isExtractingPreview {
                    extractingBanner
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()

                // ── Center CTA or unified permission card (never overlapping) ──
                if isCameraDenied {
                    cameraPermissionCard
                        .padding(.horizontal, 28)
                } else {
                    Button(action: triggerScan) {
                        centerPrompt
                    }
                    .accessibilityLabel("Scan page")
                    .accessibilityHint("Opens the scanner to capture a flashcard")
                }

                Spacer()

                // ── Camera controls ───────────────────────────────
                cameraControls
                    .padding(.horizontal, 28)
                    .padding(.bottom, 20)
            }
        }
        // Single sheet modifier: consolidates all modal sheets.
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .scanner:   scannerSheet
            case .history:   HistorySheet()
            case .paywall:   PaywallRouter { activeSheet = nil }
            case .scanPacks: ScanPackSheet { activeSheet = nil }
                                 .presentationDetents([.medium, .large])
            case .scanReview:
                ScanReviewSheet(
                    cards: reviewCards,
                    deckTitle: reviewDeckTitle
                ) {
                    reviewCards = []
                    activeSheet = nil
                }
            }
        }
        // .task(id: galleryItem) replaces .onChange + unstructured Task:
        // the modifier automatically cancels on view disappear or id change,
        // giving structured concurrency without a stored task property.
        .task(id: galleryItem) {
            guard let item = galleryItem else { return }
            // Free-tier gate: request a slot before inserting to avoid orphaned
            // failed cards. `requestScanSlot()` is the single enforcement point —
            // it checks canCreateCard and throws StoreError.scanLimitReached when
            // the quota is exhausted, so this site cannot silently skip the check.
            let slot: ScanToken
            do {
                slot = try store.requestScanSlot()
            } catch StoreError.scanLimitReached {
                activeSheet = .paywall
                galleryItem = nil
                return
            } catch {
                // Unexpected error from requestScanSlot — treat as limit reached
                // rather than silently proceeding without a valid slot.
                activeSheet = .paywall
                galleryItem = nil
                return
            }
            // Separate CancellationError (task cancelled mid-transfer — user switched
            // tabs) from a genuine load failure. `try?` would collapse both to nil and
            // show a misleading "Couldn't load" error for a normal cancellation.
            let data: Data
            do {
                guard let loaded = try await item.loadTransferable(type: Data.self) else {
                    galleryItem = nil
                    scanError = IdentifiableError(message: "Couldn't load this image. Please try a different photo.")
                    return
                }
                data = loaded
            } catch is CancellationError {
                // Task was cancelled (e.g. tab switch) — no error to show.
                // The slot token is dropped here without calling consumeSlot() —
                // no quota is debited since no card was persisted.
                galleryItem = nil
                return
            } catch {
                galleryItem = nil
                scanError = IdentifiableError(message: "Couldn't load this image. Please try a different photo.")
                return
            }

            // File-size guard: 48 MP ProRAW / HEIF images can exceed 80 MB when
            // decoded to a UIImage pixel buffer (~195 MB for 48 MP at 4 bytes/px).
            // On A12/A13 devices (3 GB RAM, ~1.5 GB available) this single decode
            // can trigger a jetsam OOM kill before Vision OCR even starts.
            // 25 MB raw bytes ≈ 6–8 MP JPEG — more than sufficient OCR resolution.
            // Users with larger images should export as JPEG from Photos first.
            let maxImportBytes = 25 * 1_024 * 1_024   // 25 MB
            guard data.count <= maxImportBytes else {
                galleryItem = nil
                scanError = IdentifiableError(
                    message: "This image is too large to import (\(data.count / (1_024 * 1_024)) MB). Please export it as a JPEG from Photos and try again."
                )
                return
            }

            let card = Flashcard(rawPhotoData: data)
            card.deck = targetDeck ?? decks.first
            modelContext.insert(card)
            do {
                try modelContext.save()
            } catch {
                AppLog.ui.warning("Gallery import save failed: \(error.localizedDescription, privacy: .public)")
                // Remove the pending-insert card from the context so it does
                // not linger as an orphaned object in future @Query results.
                // The slot token is dropped here without calling consumeSlot() —
                // no quota is debited since the card was never persisted.
                modelContext.delete(card)
                galleryItem = nil
                return
            }
            // Debit the free-card counter AFTER successful save so the counter
            // stays in sync with persisted cards. Passing the token (vs. calling
            // consumeFreeCard directly) ties the debit to this specific gate pass.
            store.consumeSlot(slot)
            // Guard cancellation before dispatching AI work.
            guard !Task.isCancelled else { return }
            isExtractingPreview = true
            let created = await AIEngine.shared.processReturningCreated(
                card: card,
                in: modelContext,
                store: store
            )
            isExtractingPreview = false
            galleryItem = nil
            if !created.isEmpty, activeSheet == nil {
                reviewDeckTitle = (targetDeck ?? decks.first)?.title ?? "General"
                reviewCards = created
                activeSheet = .scanReview
            } else if card.state == .failed {
                scanError = IdentifiableError(
                    message: card.explanation ?? "Page couldn't be read — your scan credit was refunded."
                )
            }
        }
        // Pause camera when the scanner sheet takes exclusive camera access.
        // Only .scanner requires hardware exclusion — history/paywall/scanPacks
        // sheets do not use the camera, so they leave isCameraActive unchanged.
        .onChange(of: activeSheet) { _, sheet in
            isCameraActive = (sheet != .scanner) && isTabActive
        }
        // Drive camera state from the parent's tab selection.
        // `initial: true` fires on first render — replaces the old `.onAppear`.
        // When `isTabActive` becomes false (user switches tab), camera pauses
        // immediately without relying on `.onDisappear`, which iOS 18's Tab API
        // does not call during tab switches.
        .onChange(of: isTabActive, initial: true) { _, active in
            isCameraActive = active && (activeSheet != .scanner)
        }
        // Fallback for non-Tab presentations (e.g. pushed into a NavigationStack).
        .onDisappear { isCameraActive = false }
        .alertError("Image Load Failed", item: $scanError) { _ in
            Button("OK", role: .cancel) { scanError = nil }
        }
        .confirmationDialog("Choose a deck to scan into", isPresented: $showDeckPicker, titleVisibility: .visible) {
            ForEach(decks) { deck in
                Button(deck.title) {
                    targetDeck = deck
                    activeSheet = .scanner
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: isFlashOn)
        .sensoryFeedback(.impact(weight: .light), trigger: detectedDocument != nil)
    }

    // MARK: - Upgrade Banner (hidden when user is already Pro)

    private var trialBanner: some View {
        Group {
            if !store.isPro {
                Button { activeSheet = .paywall } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2.weight(.bold))
                        Text("Upgrade to QuizzerAI Pro")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text("See plans →")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Upgrade to QuizzerAI Pro")
                .accessibilityHint("Opens subscription plans")
            }
        }
    }

    // MARK: - Free Card Counter

    @ViewBuilder
    private var freeCardCounter: some View {
        if !store.isPro {
            FreeCardCounter(
                freeRemaining: store.freeCardsRemaining,
                bonusScansRemaining: store.bonusScansRemaining,
                freeCardLimit: StoreManager.freeCardLimit,
                onOpenScanPacks: { activeSheet = .scanPacks },
                onOpenPaywall: { activeSheet = .paywall }
            )
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            // History button
            Button { activeSheet = .history } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Scan history")
            .accessibilityHint("View all previously scanned cards")

            Spacer()

            // Pro badge — opens paywall for free users; inert for Pro users (M-19)
            Button { if !store.isPro { activeSheet = .paywall } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "crown.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColor.warning)
                    Text("Pro")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        }
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.isPro ? "QuizzerAI Pro — active" : "Upgrade to Pro")
            .accessibilityHint(store.isPro ? "" : "Opens subscription plans")
        }
    }

    // MARK: - Center Prompt

    private var centerPrompt: some View {
        VStack(spacing: 22) {
            Text(detectedDocument != nil ? "Page detected — tap to scan" : "Scan a page to create flashcards")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())

            // Large + icon — the primary tap target
            ZStack {
                Circle()
                    .fill(detectedDocument != nil ? AppColor.brand.opacity(0.22) : Color.white.opacity(0.08))
                    .frame(width: 100, height: 100)
                    .overlay(
                        Circle()
                            .strokeBorder(detectedDocument != nil ? AppColor.brand : Color.white.opacity(0.22), lineWidth: 1.5)
                    )

                Image(systemName: detectedDocument != nil ? "viewfinder" : "plus")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 40)
    }

    // MARK: - Unified Camera Permission Card (zero overlap)

    private var cameraPermissionCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(AppColor.brand)

            Text("Camera Access Needed")
                .font(.headline)
                .foregroundStyle(.white)

            Text("QuizzerAI uses your camera to scan textbook pages and notes into flashcards. You can also import photos from your library.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.78))
                .multilineTextAlignment(.center)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("Open Settings")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.onBrand)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(AppColor.brand, in: Capsule())
            }
            .padding(.top, 4)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
    }

    // MARK: - Live Extraction Banner

    private var extractingBanner: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(.white)
                .scaleEffect(0.85)
            Text("Nori is reading your page…")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
    }

    // MARK: - Camera Controls

    private var cameraControls: some View {
        HStack(alignment: .center) {
            // Flashlight
            Button {
                isFlashOn.toggle()
            } label: {
                Image(systemName: isFlashOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(isFlashOn ? Color(hex: "#FFD54F") : .white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isFlashOn ? "Turn off flashlight" : "Turn on flashlight")

            Spacer()

            // Main shutter (scan trigger)
            Button { triggerScan() } label: {
                ZStack {
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 3.5)
                        .frame(width: 78, height: 78)
                    Circle()
                        .fill(Color.white.opacity(0.15))
                        .frame(width: 64, height: 64)
                }
            }
            .buttonStyle(ShutterButtonStyle())
            .accessibilityLabel("Scan page")
            .accessibilityHint("Captures the current view and creates a flashcard")

            Spacer()

            // Gallery picker — import image from Photos library
            PhotosPicker(selection: $galleryItem, matching: .images) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 22))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Import from Photos")
            .accessibilityHint("Choose an image from your photo library to create a flashcard")
        }
    }

    // MARK: - Scanner Sheet

    @ViewBuilder
    private var scannerSheet: some View {
        if let deck = targetDeck ?? decks.first {
            DocumentScannerView(
                deck: deck,
                onCardsCreated: { seedCards in
                    extractAndReview(seedCards: seedCards, deckTitle: deck.title)
                },
                onLimitHit: { activeSheet = .paywall }
            )
        } else {
            // No decks yet — show inline message
            VStack(spacing: 20) {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 52))
                    .foregroundStyle(AppColor.brand)
                Text("Create a deck first")
                    .font(.title3.weight(.semibold))
                Text("Go to the Decks tab and create a deck before scanning.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .presentationDetents([.medium])
        }
    }

    // MARK: - Action

    private func triggerScan() {
        if decks.isEmpty {
            // Auto-create a default class + deck so the user can start scanning immediately.
            // This eliminates the "Create a deck first" dead end for new users.
            let defaultClass = StudyClass(name: "My Notes")
            let defaultDeck = Deck(title: "General")
            defaultDeck.studyClass = defaultClass
            modelContext.insert(defaultClass)
            modelContext.insert(defaultDeck)
            do {
                try modelContext.save()
            } catch {
                AppLog.ui.warning("Auto-create default deck failed: \(error.localizedDescription, privacy: .public)")
            }
            targetDeck = defaultDeck
            activeSheet = .scanner
        } else if decks.count == 1 {
            targetDeck = decks.first
            activeSheet = .scanner
        } else {
            showDeckPicker = true       // let user pick which deck
        }
    }

    /// Runs on-device AI extraction on newly scanned seed cards and opens
    /// `ScanReviewSheet` so the user can keep, edit, or discard extracted cards.
    private func extractAndReview(seedCards: [Flashcard], deckTitle: String) {
        Task { @MainActor in
            isExtractingPreview = true
            var allExtracted: [Flashcard] = []
            for seed in seedCards {
                let created = await AIEngine.shared.processReturningCreated(
                    card: seed,
                    in: modelContext,
                    store: store
                )
                allExtracted.append(contentsOf: created)
            }
            isExtractingPreview = false
            if !allExtracted.isEmpty, activeSheet == nil {
                reviewDeckTitle = deckTitle
                reviewCards = allExtracted
                activeSheet = .scanReview
            } else if let failed = seedCards.first(where: { $0.state == .failed }) {
                scanError = IdentifiableError(
                    message: failed.explanation ?? "Page couldn't be read — your scan credit was refunded."
                )
            }
        }
    }
}

// MARK: - Live Document Edge Overlay

/// Draws a smooth translucent Liquid Glass quadrilateral around a detected page
/// in the live camera viewfinder.
private struct LiveDocumentOverlay: View {
    let quad: DocumentQuad

    var body: some View {
        GeometryReader { geo in
            let path = quad.path(in: geo.size)
            ZStack {
                path.fill(AppColor.brand.opacity(0.14))
                path.stroke(
                    AppColor.brand,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                )
                .shadow(color: AppColor.brand.opacity(0.45), radius: 8)
            }
        }
    }
}

// MARK: - Free Card Counter

/// Shows remaining free-scan count, progress ring, and "Buy more"/"Upgrade" buttons.
///
/// Extracted from `ScanHomeView.freeCardCounter` so SwiftUI can diff the three
/// Int inputs independently of `ScanHomeView`'s camera and sheet state — the strip
/// will not re-render when, say, `isFlashOn` changes but scan counts haven't.
///
/// The parent `freeCardCounter` computed var retains the `!store.isPro` guard so
/// this struct always renders (no conditional inside) and SwiftUI identity is stable.
private struct FreeCardCounter: View {
    let freeRemaining: Int
    let bonusScansRemaining: Int
    let freeCardLimit: Int
    let onOpenScanPacks: () -> Void
    let onOpenPaywall: () -> Void

    var body: some View {
        let total = freeCardLimit
        let freeProgress = Double(total - freeRemaining) / Double(total)
        let hasBonus = bonusScansRemaining > 0
        let isLow  = freeRemaining <= 2 && !hasBonus
        let isZero = freeRemaining == 0 && !hasBonus

        VStack(spacing: 6) {
            HStack(spacing: 10) {
                // Mini progress ring — decorative; the adjacent text label conveys
                // the count, so the ring adds no semantic value for VoiceOver users.
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.2), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: freeProgress)
                        .stroke(
                            isZero ? AppColor.destructive : (isLow ? AppColor.warning : Color.white),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isZero
                         ? "No free scans left"
                         : "\(freeRemaining) of \(total) free scans remaining")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isZero ? AppColor.destructive : (isLow ? AppColor.warning : .white))

                    if hasBonus {
                        Text("+ \(bonusScansRemaining) bonus scans")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppColor.success)
                    }
                }

                Spacer()

                if isLow || isZero {
                    // Two action buttons when running low.
                    // Both are explicit `Button(action:)` calls — no outer tap gesture
                    // that could fire concurrently and cause double-navigation.
                    HStack(spacing: 6) {
                        Button(action: onOpenScanPacks) {
                            Text("Buy more")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(AppColor.success))
                        }
                        Button(action: onOpenPaywall) {
                            Text("Upgrade")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(isZero ? AppColor.destructive : AppColor.warning)
                                )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

// MARK: - Shutter Button Style

/// Spring press-down feedback for the shutter ring.
private struct ShutterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
