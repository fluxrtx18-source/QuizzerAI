import SwiftUI
import VisionKit
import SwiftData
import os

/// Wraps VNDocumentCameraViewController for use in SwiftUI.
///
/// **Normal mode** (`replacementCard == nil`):
///   Inserts one new `Flashcard` per scanned page into `deck`.
///
/// **Replacement mode** (`replacementCard != nil`):
///   Updates the existing card's `rawPhotoData` with the *first* scanned page,
///   resets its state to `.pending` (so AI re-processes it), and clears any
///   previously extracted Q&A. No new cards are inserted.
struct DocumentScannerView: UIViewControllerRepresentable {
    let deck: Deck
    /// When set, replaces this card's photo instead of creating new cards.
    var replacementCard: Flashcard? = nil
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(StoreManager.self) private var store

    // Called back with the count of pages saved (1 in replacement mode).
    var onComplete: ((Int) -> Void)?
    /// Called with the newly inserted pending seed cards after a normal-mode scan
    /// succeeds so callers can immediately run AI extraction and show `ScanReviewSheet`.
    var onCardsCreated: (([Flashcard]) -> Void)? = nil
    /// Called when the free-tier limit was hit during a batch scan.
    /// The presenting view should use this to show the paywall.
    var onLimitHit: (() -> Void)?
    /// Called when a SwiftData save fails so the presenting view can surface an alert.
    /// Replaces the silent `onComplete?(0)` that previously swallowed save errors.
    var onError: ((Error) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(
            deck: deck,
            replacementCard: replacementCard,
            modelContext: modelContext,
            dismiss: dismiss,
            store: store,
            onComplete: onComplete,
            onCardsCreated: onCardsCreated,
            onLimitHit: onLimitHit,
            onError: onError
        )
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    // MARK: - Coordinator

    // VNDocumentCameraViewControllerDelegate callbacks are always delivered on the main
    // thread, so @MainActor is correct. @preconcurrency suppresses the conformance
    // isolation diagnostic — the ObjC protocol predates Swift concurrency.
    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        private let deck: Deck
        private let replacementCard: Flashcard?
        private let modelContext: ModelContext
        private let dismiss: DismissAction
        private let store: StoreManager
        private let onComplete: ((Int) -> Void)?
        private let onCardsCreated: (([Flashcard]) -> Void)?
        private let onLimitHit: (() -> Void)?
        private let onError: ((Error) -> Void)?

        init(
            deck: Deck,
            replacementCard: Flashcard?,
            modelContext: ModelContext,
            dismiss: DismissAction,
            store: StoreManager,
            onComplete: ((Int) -> Void)?,
            onCardsCreated: (([Flashcard]) -> Void)?,
            onLimitHit: (() -> Void)?,
            onError: ((Error) -> Void)?
        ) {
            self.deck = deck
            self.replacementCard = replacementCard
            self.modelContext = modelContext
            self.dismiss = dismiss
            self.store = store
            self.onComplete = onComplete
            self.onCardsCreated = onCardsCreated
            self.onLimitHit = onLimitHit
            self.onError = onError
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            if let target = replacementCard {
                // ── Replacement mode ─────────────────────────────────────────
                // Take only the first page and overwrite the existing card.
                guard
                    scan.pageCount > 0,
                    let data = scan.imageOfPage(at: 0).jpegData(compressionQuality: 0.8)
                else {
                    dismiss()
                    return
                }
                target.rawPhotoData = data
                // Reset AI-extracted fields so the engine re-processes from scratch.
                target.question    = nil
                target.answer      = nil
                target.explanation = nil
                target.difficulty  = nil
                target.state       = .pending

                do {
                    try modelContext.save()
                    onComplete?(1)
                } catch {
                    AppLog.camera.warning("DocumentScanner rescan save failed: \(error.localizedDescription, privacy: .public)")
                    onError?(error)
                }
            } else {
                // ── Normal mode ───────────────────────────────────────────────
                // Insert one new Flashcard per scanned page, respecting the free-tier limit.
                //
                // A local shadow counter (`freeCardsQueued`) tracks how many free cards
                // this batch intends to consume. The loop checks the store's published
                // remaining count minus this local offset so that a user with 1 free
                // card left can't scan 20 pages. Actual Keychain writes are deferred
                // until AFTER `modelContext.save()` succeeds — matching the safe
                // pattern in ScanHomeView's gallery-import path.
                var saved = 0
                var insertedCards: [Flashcard] = []
                var freeCardsQueued  = 0   // shadow counter for free-tier draws
                var bonusCardsQueued = 0   // shadow counter for bonus-scan draws
                var hitFreeLimit = false   // true only when loop stopped due to the gate
                for pageIndex in 0 ..< scan.pageCount {
                    // Early exit: once the free-tier limit is hit (set inside the
                    // autoreleasepool closure below), skip remaining pages without
                    // allocating any new UIImage bitmaps. The `break` must live
                    // outside the closure because `break` is unavailable inside an
                    // autoreleasepool body (closures cannot propagate control flow).
                    if hitFreeLimit { break }

                    // autoreleasepool releases each page's decoded UIImage bitmap
                    // before the next page is fetched. Without it, VNDocumentCameraScan
                    // holds all decoded frames in the autorelease pool until the loop
                    // exits — a 20-page scan can briefly peak at 100–300 MB of live
                    // bitmaps on older devices (3 GB RAM), risking a jetsam OOM kill
                    // mid-encode. The pool ensures each 5–15 MB frame is reclaimed
                    // before its successor is allocated.
                    autoreleasepool {
                        // Gate: allow the page if Pro, still has free cards, or has bonus scans.
                        // Both counters shadow in-batch draws so a user with exactly N remaining
                        // slots can't scan N+1 pages before any Keychain write fires.
                        let freeAvailable  = (store.freeCardsRemaining  - freeCardsQueued)  > 0
                        let bonusAvailable = (store.bonusScansRemaining - bonusCardsQueued) > 0
                        let canCreate = store.isPro || freeAvailable || bonusAvailable
                        // `return` exits the autoreleasepool closure (not the for-loop).
                        // `hitFreeLimit = true` carries the signal out so the outer
                        // `if hitFreeLimit { break }` fires on the next iteration.
                        guard canCreate else { hitFreeLimit = true; return }

                        let image = scan.imageOfPage(at: pageIndex)
                        // JPEG encoding can fail on corrupted capture data — `return` skips
                        // the page but does NOT set hitFreeLimit, so we don't falsely trigger
                        // the paywall when the shortfall was caused by a bad image.
                        guard let data = image.jpegData(compressionQuality: 0.8) else { return }

                        let card = Flashcard(rawPhotoData: data)
                        card.deck = deck
                        deck.flashcards.append(card)
                        modelContext.insert(card)
                        insertedCards.append(card)
                        // Track which quota pool this page draws from so we call
                        // consumeFreeCard() the right number of times after save.
                        // consumeFreeCard() handles priority internally (free first, then bonus).
                        if !store.isPro {
                            if freeAvailable { freeCardsQueued += 1 }
                            else             { bonusCardsQueued += 1 }
                        }
                        saved += 1
                    } // end autoreleasepool
                }

                do {
                    try modelContext.save()
                    // Consume AFTER successful save so Keychain counters stay in sync
                    // with persisted cards. consumeFreeCard() debits free cards first,
                    // then bonus scans — matching the gate logic above.
                    for _ in 0 ..< freeCardsQueued  { store.consumeFreeCard() }
                    for _ in 0 ..< bonusCardsQueued { store.consumeFreeCard() }
                    onComplete?(saved)
                    if !insertedCards.isEmpty {
                        onCardsCreated?(insertedCards)
                    }
                } catch {
                    AppLog.camera.warning("DocumentScanner save failed: \(error.localizedDescription, privacy: .public)")
                    // Rollback removes the inserted-but-unsaved Flashcard objects from
                    // the in-memory model graph. Without this, they remain as phantom
                    // objects: visible to @Query results but absent from the persistent
                    // store, causing duplicate-card ghosts after the next successful save.
                    modelContext.rollback()
                    onError?(error)
                }

                let hitLimit = !store.isPro && hitFreeLimit
                if hitLimit {
                    // Dismiss first, then surface the paywall after a short delay so
                    // UIKit has finished tearing down the scanner sheet before a new
                    // sheet is presented. Using Task keeps us on the main actor and
                    // makes the delay cancellation-aware — unlike DispatchQueue.asyncAfter.
                    dismiss()
                    Task { @MainActor in
                        do {
                            try await Task.sleep(for: .milliseconds(400))
                        } catch {
                            return  // Task cancelled — do not surface the paywall
                        }
                        onLimitHit?()
                    }
                    return
                }
            }

            dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            dismiss()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            AppLog.camera.warning("DocumentScanner error: \(error.localizedDescription, privacy: .public)")
            onComplete?(0)
            dismiss()
        }
    }
}
