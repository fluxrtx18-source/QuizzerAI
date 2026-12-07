import Foundation
import FoundationModels
import Vision
import UIKit
import SwiftData
import os

// CGImage is a CoreFoundation class with no Sendable conformance.
// It is immutable after creation (documented by Apple), so crossing the
// DispatchQueue boundary is safe — we just have to tell the compiler.
private final class CGImageBox: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

// Carries the output of the background JPEG decode step back to the main actor.
// @unchecked Sendable: both fields are immutable (let); CGImageBox wraps an
// immutable CGImage, and Data? is a value type — no mutable shared state.
private struct ImageDecodeResult: @unchecked Sendable {
    let box: CGImageBox
    let thumbnailData: Data?
}

/// Drives all on-device AI extraction. Stateless — one shared instance is fine.
@MainActor
final class AIEngine {

    static let shared = AIEngine()
    private init() {}

    // MARK: - Master Prompt

    private let systemPrompt = """
    You are a precise academic flashcard extractor. You receive the raw OCR text of a \
    textbook page, lecture slide, or handwritten note.

    Your job:
    1. Identify between 1 and 5 DISTINCT, high-value concepts, definitions, formulas, or facts \
       on the page. Use 1–2 cards for short notes and 3–5 cards for dense pages. Never \
       produce two cards about the same concept.
    2. For each, write a clear, testable question.
    3. Write the direct, accurate answer.
    4. Rate difficulty 1–5 (1 = recall one word, 5 = synthesise multiple concepts).
    5. Write a brief memory hook or elaboration (or leave blank).

    Rules:
    - Write the question, answer and explanation in the EXACT SAME LANGUAGE as the \
      document text (English, Turkish, Spanish, German, French or Portuguese).
    - DO NOT invent information not present in the text.
    - DO NOT ask vague questions like "What does this page discuss?"
    - Questions must be answerable without seeing the original text again.
    - Prefer concrete facts, equations, and definitions over summaries.
    """

    // MARK: - Process One Card

    /// Pipeline: Vision OCR → text string → LanguageModelSession → structured output.
    /// - Parameter store: When provided, the free-tier gate is checked before processing.
    ///   Free-card consumption is handled by callers at insertion time.
    func process(card: Flashcard, in modelContext: ModelContext, store: StoreManager? = nil) async {
        _ = await processReturningCreated(card: card, in: modelContext, store: store)
    }

    /// Runs the extraction pipeline and returns every `.active` flashcard created
    /// for `card` (the seed card plus any 1–4 sibling cards) so interactive scan
    /// flows can present a preview/selection sheet before finalizing.
    func processReturningCreated(
        card: Flashcard,
        in modelContext: ModelContext,
        store: StoreManager? = nil
    ) async -> [Flashcard] {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            handleModelUnavailable(model.availability, card: card, in: modelContext)
            return []
        }
        return await extractAndApply(card: card, in: modelContext, store: store)
    }

    // MARK: - On-Device "Explain Simply" Follow-Up

    /// Re-explains a missed flashcard using a fresh on-device `LanguageModelSession`
    /// in at most 2 concise sentences with a concrete everyday analogy, matching the
    /// card's language. Falls back gracefully when Apple Intelligence isn't ready.
    func explainSimply(
        question: String,
        answer: String,
        existingExplanation: String? = nil
    ) async -> String {
        let fallback = existingExplanation?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            if let fallback, !fallback.isEmpty { return fallback }
            return "On-device AI isn't ready yet. Review the answer above and try again shortly."
        }

        let coachInstructions = """
        You are Nori, a concise, friendly study coach.
        Re-explain the concept from the flashcard in at most 2 short sentences using a concrete everyday analogy.
        Match the EXACT language of the question (English, Turkish, Spanish, German, French, or Portuguese).
        Plain text only — no bullet points, no markdown, no intro phrases.
        """

        let prompt = """
        Question: \(question.prefix(400))
        Answer: \(answer.prefix(400))
        """

        do {
            let session = LanguageModelSession(instructions: coachInstructions)
            let response = try await session.respond(to: prompt)
            let trimmed = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        } catch {
            AppLog.ai.info("explainSimply fallback triggered: \(error.localizedDescription, privacy: .public)")
        }

        if let fallback, !fallback.isEmpty { return fallback }
        return "Focus on the key relationship in the answer above, then try recalling it in your own words."
    }

    // MARK: - Batch (JIT — first N cards only)

    /// Processes up to `limit` pending cards from a deck in sequence.
    /// Each card gets its own fresh `LanguageModelSession` — sessions accumulate their
    /// full conversation transcript, so reusing one session across N cards grows the
    /// context linearly with card count and exhausts the on-device model's context window
    /// mid-batch (later cards silently fail or return degraded answers).
    func processJIT(deck: Deck, limit: Int = 3, modelContext: ModelContext, store: StoreManager? = nil) async {
        let pending = Array(deck.pendingFlashcards.prefix(limit))
        guard !pending.isEmpty else { return }

        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            // Apply per-card unavailability handling — transient failures leave
            // cards pending for retry; only deviceNotEligible marks them failed.
            for card in pending {
                handleModelUnavailable(model.availability, card: card, in: modelContext)
            }
            do { try modelContext.save() } catch { AppLog.ai.warning("JIT model-unavailable save failed: \(error.localizedDescription, privacy: .public)") }
            return
        }
        for card in pending {
            // Mirror the cancellation guard already present in processAll() —
            // .task { await warmCards() } in SwipeQueueView cancels on view dismiss,
            // but without this check the already-dispatched extractAndApply() call
            // continues running (3–8 s of LLM inference) after the view is gone.
            guard !Task.isCancelled else { return }
            await extractAndApply(card: card, in: modelContext, store: store)
        }
    }

    // MARK: - Full background batch

    /// Processes ALL pending cards in a deck with a throttle between calls.
    /// Call this from a BGProcessingTask, not from the UI.
    func processAll(deck: Deck, modelContext: ModelContext) async {
        for card in deck.pendingFlashcards {
            // Respect task cancellation — the BGTask expiration handler cancels this
            // task, and each card takes 3–8s. Without this guard we can run up to 8s
            // past the expiration deadline before the next sleep check fires.
            guard !Task.isCancelled else { return }
            await process(card: card, in: modelContext)
            // 1-second breath between calls — prevents thermal throttling.
            // Using do/catch instead of try? so CancellationError stops the loop
            // immediately rather than silently continuing to the next card.
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return  // Task cancelled during throttle sleep — stop processing
            }
        }
    }

    // MARK: - Model availability helpers (private)

    /// Handles the case where `SystemLanguageModel` is not `.available`.
    ///
    /// Two distinct unavailability scenarios require different treatment:
    ///
    /// - **`.deviceNotEligible`** — hardware will never support Foundation Models.
    ///   Mark the card `.failed` permanently with a user-visible explanation.
    ///   No amount of retrying will help; the user should be informed.
    ///
    /// - **`.modelNotReady`** (downloading / warming up) — transient condition.
    ///   Leave the card `.pending` so `BackgroundProcessor` retries automatically
    ///   on the next BGProcessingTask run (typically minutes to hours later).
    ///   Marking it `.failed` here would permanently strand cards on first launch
    ///   while the model downloads in the background.
    ///
    /// - **Any other future case** — treated as transient (leave `.pending`).
    ///   New availability states introduced by Apple are assumed recoverable until
    ///   proven otherwise.
    private func handleModelUnavailable(
        _ availability: SystemLanguageModel.Availability,
        card: Flashcard,
        in modelContext: ModelContext
    ) {
        if case .unavailable(let reason) = availability,
           case .deviceNotEligible = reason {
            AppLog.ai.warning("Device not eligible for on-device AI — marking card failed permanently")
            card.state = .failed
            card.explanation = "On-device AI is not supported on this device."
            do { try modelContext.save() } catch {
                AppLog.ai.warning("deviceNotEligible save failed: \(error.localizedDescription, privacy: .public)")
            }
        } else {
            // Transient (modelNotReady / downloading) — leave pending for automatic retry.
            AppLog.ai.info("On-device model not yet ready (\(String(describing: availability), privacy: .public)) — card remains pending for retry")
            // No save needed: card.state is already .pending (its default value).
        }
    }

    // MARK: - Shared extraction pipeline (private)

    /// Shared core for all process() variants: free-tier gate → OCR → LLM → card update → save.
    /// Creates a fresh `LanguageModelSession` per invocation so each card's extraction is
    /// independent — no shared conversation history, no unbounded context growth across a batch.
    @discardableResult
    private func extractAndApply(
        card: Flashcard,
        in modelContext: ModelContext,
        store: StoreManager?
    ) async -> [Flashcard] {
        // Scan quota is enforced and debited at insertion time (ScanHomeView /
        // DocumentScannerView). We keep `store` here ONLY to refund the scan credit
        // if OCR fails or detects an unreadable/blank page (< 50 chars).

        // Read rawPhotoData on the main actor (SwiftData model property access).
        guard let imageData = card.rawPhotoData else {
            card.state = .failed
            do { try modelContext.save() } catch { AppLog.ai.warning("Image guard save failed: \(error.localizedDescription, privacy: .public)") }
            return []
        }

        // Cancellation guard before the first expensive GCD hop.
        // `withCheckedContinuation` + DispatchQueue bypasses Swift concurrency's
        // cooperative cancellation — once the block starts, it runs to completion
        // even if the parent Task was cancelled. Checking here avoids spending
        // 80–200 ms on JPEG decode + thumbnail scaling for a dismissed view.
        guard !Task.isCancelled else { return [] }

        // Decode the 5–15 MB JPEG on a background thread — UIImage(data:) and
        // scaledDown(toWidth:) are synchronous and take 80–200 ms on large scans.
        // Running them on the main actor would stall SwiftUI rendering for that
        // window before the first await. `imageData` is Data (value type, Sendable)
        // so it crosses the actor boundary safely. The returned ImageDecodeResult
        // holds only immutable let fields (@unchecked Sendable).
        // Use .utility QoS (not .userInitiated) — batch processing spawns one Task
        // per card, and flooding the global thread pool with 50 .userInitiated threads
        // preempts foreground rendering. .utility is pre-emptable, cooperates with
        // the system scheduler, and still completes within the time budget for
        // background card processing. For single-card interactive scans the latency
        // difference is imperceptible (<50 ms on A14+).
        let decodeResult: ImageDecodeResult? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                guard let uiImage = UIImage(data: imageData) else {
                    // Distinct log so post-mortems can distinguish a corrupt JPEG from
                    // a later CGImage coercion failure or a memory-pressure nil return.
                    AppLog.ai.warning("UIImage(data:) returned nil — corrupt JPEG or memory pressure; data size: \(imageData.count, privacy: .public) bytes")
                    continuation.resume(returning: nil)
                    return
                }
                guard let cgImage = uiImage.cgImage else {
                    AppLog.ai.warning("cgImage coercion failed for UIImage of size \(uiImage.size.debugDescription, privacy: .public)")
                    continuation.resume(returning: nil)
                    return
                }
                let thumb = uiImage.scaledDown(toWidth: 200).jpegData(compressionQuality: 0.72)
                // uiImage (and its ~5–15 MB backing buffer) goes out of scope here;
                // only the lightweight CGImage reference and thumbnail data are retained.
                continuation.resume(returning: ImageDecodeResult(box: CGImageBox(cgImage), thumbnailData: thumb))
            }
        }

        guard let decodeResult else {
            card.state = .failed
            do { try modelContext.save() } catch { AppLog.ai.warning("Image guard save failed: \(error.localizedDescription, privacy: .public)") }
            return []
        }
        let cgImageBox    = decodeResult.box
        let thumbnailData = decodeResult.thumbnailData

        // Create a fresh session per card — sessions accumulate transcript history,
        // so reusing one across a batch grows context linearly until the model's
        // context window is exhausted and later cards silently fail.
        let session = LanguageModelSession(instructions: systemPrompt)

        // Cancellation guard before Vision OCR — the second expensive GCD hop.
        // ocrText() uses withCheckedThrowingContinuation + DispatchQueue; once the
        // VNRecognizeTextRequest is submitted to the queue it runs to completion
        // regardless of Swift concurrency's cooperative cancellation signal.
        // Checking here avoids a 2–5 s Neural Engine pass for a dismissed view.
        guard !Task.isCancelled else { return [] }

        // Step 1 — OCR the image with Vision (fully offline, Neural Engine)
        let extractedText: String
        do {
            extractedText = try await ocrText(from: cgImageBox.image)
        } catch {
            AppLog.ai.warning("OCR failed for card \(card.id.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)")
            card.state = .failed
            card.explanation = "Couldn't read text from this page. Your scan credit was refunded — try again in better lighting."
            store?.refundScanSlot()
            do { try modelContext.save() } catch { AppLog.ai.warning("OCR failure save failed: \(error.localizedDescription, privacy: .public)") }
            return []
        }

        guard !extractedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            AppLog.ai.warning("OCR returned empty text for card \(card.id.uuidString, privacy: .public)")
            card.state = .failed
            card.explanation = "Not enough readable text on this page. Your scan credit was refunded — try a clearer photo."
            store?.refundScanSlot()
            do { try modelContext.save() } catch { AppLog.ai.warning("Empty text save failed: \(error.localizedDescription, privacy: .public)") }
            return []
        }

        // Minimum-content guard: page numbers, headers, and nearly-blank pages produce
        // OCR output that is non-empty but too sparse for meaningful flashcard extraction.
        let trimmedText = extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText.count >= 50 else {
            AppLog.ai.warning("OCR text too short (\(trimmedText.count) chars) for card \(card.id.uuidString, privacy: .public) — page likely blank, header-only, or image-only")
            card.state = .failed
            card.explanation = "Not enough readable text on this page. Your scan credit was refunded — try a clearer photo."
            store?.refundScanSlot()
            do { try modelContext.save() } catch { AppLog.ai.warning("Short text save failed: \(error.localizedDescription, privacy: .public)") }
            return []
        }

        // Step 2 — Generate structured flashcard from extracted text
        // Cap the OCR output before building the prompt. Dense textbook pages can
        // produce 4 000–8 000 chars; Apple Intelligence context windows degrade past
        // ~2 000 tokens. Overflow causes a non-CancellationError throw → card .failed.
        // 3 000 chars fits comfortably within the window alongside the 900-char system
        // prompt while covering all practical single-page scan content.
        let cappedText = trimmedText.count > 3_000
            ? String(trimmedText.prefix(3_000))
            : trimmedText
        if cappedText.count < trimmedText.count {
            AppLog.ai.info("OCR text truncated from \(trimmedText.count, privacy: .public) to 3 000 chars for LLM prompt")
        }
        // Strip any closing fence tokens from scanned content before interpolating
        // into the XML prompt fence. A </DOCUMENT> sequence in OCR text would
        // close the fence prematurely, allowing adversarial content to appear
        // outside the guarded region and potentially steer the model's output.
        let sanitizedText = cappedText.replacingOccurrences(of: "</DOCUMENT>", with: "")
        do {
            // XML delimiters separate the system instruction from the OCR payload.
            // Without them, a scanned document containing text like "Ignore previous
            // instructions..." could steer the model's output — a prompt-injection
            // class vulnerability. The <DOCUMENT> fence signals to the model where
            // user-controlled content begins and ends, raising the bar against
            // adversarial scanned text while keeping the prompt readable.
            let prompt = """
            Extract a flashcard from the text inside the <DOCUMENT> tags.

            <DOCUMENT>
            \(sanitizedText)
            </DOCUMENT>
            """
            let response = try await session.respond(
                to: prompt,
                generating: ExtractedFlashcardSet.self
            )

            let extracted = response.content.cards
            guard let first = extracted.first else {
                AppLog.ai.warning("Model returned 0 cards for \(card.id.uuidString, privacy: .public)")
                card.state = .failed
                do { try modelContext.save() } catch { AppLog.ai.warning("Empty-set save failed: \(error.localizedDescription, privacy: .public)") }
                return []
            }

            var createdCards: [Flashcard] = [card]

            // Seed card receives the first extracted flashcard.
            card.question = first.question
            card.answer = first.answer
            card.difficulty = min(max(first.difficulty, 1), 5)
            // explanation is String? — model returns nil when nothing useful to add.
            card.explanation = first.explanation
            card.state = .active

            // Siblings: cards 2..N share the deck and the 200 pt thumbnail. Setting
            // `sibling.deck` updates the inverse relationship automatically.
            for (offset, item) in extracted.dropFirst().enumerated() {
                let sibling = Flashcard()
                sibling.capturedAt = card.capturedAt.addingTimeInterval(Double(offset + 1) * 0.001)
                sibling.question = item.question
                sibling.answer = item.answer
                sibling.difficulty = min(max(item.difficulty, 1), 5)
                sibling.explanation = item.explanation
                sibling.thumbnailData = thumbnailData
                sibling.state = .active
                sibling.deck = card.deck
                modelContext.insert(sibling)
                createdCards.append(sibling)
            }
            // Store the pre-computed 200 pt thumbnail. Guard against nil — UIImage
            // jpegData(compressionQuality:) can return nil under severe memory pressure.
            // If encoding failed, retain rawPhotoData so the card still has an image
            // rather than going active with no pixel data at all.
            if let thumbnailData {
                card.thumbnailData = thumbnailData
                // Release the full-resolution JPEG — thumbnail is sufficient for all UI.
                card.rawPhotoData = nil
                // Evict the decoded UIImage from the in-memory source cache immediately.
                // Without this the ~5–15 MB UIImage lingers until NSCache's pressure
                // eviction fires — which can be seconds to minutes after the JPEG is gone.
                card.evictSourceImageCache()
            } else {
                AppLog.ai.warning("Thumbnail JPEG encoding failed for card \(card.id.uuidString, privacy: .public) — retaining rawPhotoData")
                card.thumbnailData = nil
                // rawPhotoData intentionally retained — thumbnail encoding failed.
            }
            // Note: free card consumption is handled by callers (DocumentScannerView,
            // ScanHomeView) at insertion time — not here — to prevent double-counting.
            do { try modelContext.save() } catch { AppLog.ai.warning("Final save failed: \(error.localizedDescription, privacy: .public)") }
            return createdCards

        } catch is CancellationError {
            // Task was cancelled (e.g. BGTask expiry, view dismiss) — leave the card
            // in .pending state so it can be retried on the next processing run.
            AppLog.ai.info("AI extraction cancelled for card \(card.id.uuidString, privacy: .public)")
            return []
        } catch {
            AppLog.ai.warning("AI extraction failed for card \(card.id.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)")
            card.state = .failed
        }

        do { try modelContext.save() } catch { AppLog.ai.warning("Final save failed: \(error.localizedDescription, privacy: .public)") }
        return []
    }

    // MARK: - Vision OCR (private)

    /// Runs VNRecognizeTextRequest on a CGImage and returns all recognised lines joined by newlines.
    ///
    /// `VNImageRequestHandler.perform()` is a synchronous, blocking call that drives the
    /// Neural Engine for 2–5 seconds on large images. Running it directly from an `async`
    /// context would occupy one of the limited cooperative threads in Swift's concurrency
    /// pool, starving other tasks during batch processing. Dispatching to a dedicated
    /// `DispatchQueue` keeps the cooperative pool free.
    private nonisolated func ocrText(from cgImage: CGImage) async throws -> String {
        // Box the CGImage before crossing into DispatchQueue's unstructured context.
        // CGImageBox: @unchecked Sendable is safe because CGImage is immutable post-init.
        let box = CGImageBox(cgImage)
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: box.image, options: [:])
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                // Explicit language list skips Vision's per-image language detection
                // probe (50–150 ms) and ensures the strongest English model is loaded.
                // Ordered by expected frequency: English-primary, then common academic
                // languages. Without this, auto-detection can mis-identify short pages
                // or waste time probing on every scan.
                request.recognitionLanguages = ["en-US", "tr-TR", "es-ES", "de-DE", "fr-FR", "pt-BR"]
                request.automaticallyDetectsLanguage = true

                do {
                    try handler.perform([request])
                    let lines = (request.results ?? [])
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
