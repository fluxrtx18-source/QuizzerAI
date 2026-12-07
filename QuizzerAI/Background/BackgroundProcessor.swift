import Foundation
import BackgroundTasks
import SwiftData
import os

// BGProcessingTask is an ObjC class with no Sendable conformance.
// We own the scheduling guarantee (BGTaskScheduler calls using: nil → main queue),
// so the box is safe even though the compiler can't verify it statically.
private final class BGTaskBox: @unchecked Sendable {
    let task: BGProcessingTask
    init(_ task: BGProcessingTask) { self.task = task }
}

/// Registers and handles the BGProcessingTask that chews through pending flashcards
/// while the device is plugged in overnight.
///
/// Owns the `ModelContainer` it processes against — injected at construction time
/// rather than read from a global `static var activeContainer`. This eliminates the
/// critical-ordering requirement that previously existed: callers no longer need to
/// set a container before calling `registerTask()`, because the object cannot exist
/// without a container.
///
/// Lifecycle: create one instance in `App.init()`, store it in `@State`, call
/// `scheduleIfNeeded()` from the background-notification handler.
@MainActor
final class BackgroundProcessor {

    /// Must also appear in Info.plist under BGTaskSchedulerPermittedIdentifiers.
    static let taskIdentifier = "com.quizzerai.process-flashcards"

    private let container: ModelContainer

    // MARK: - Init

    /// Creates the processor with an owned container and immediately registers the
    /// BGProcessingTask handler. Must be called before `applicationDidFinishLaunching`
    /// returns — `QuizzerAIApp.init()` satisfies this requirement because App.init()
    /// is called synchronously during application setup.
    init(container: ModelContainer) {
        self.container = container
        registerTask()
    }

    // MARK: - Registration (called once from init)

    private func registerTask() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.taskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let self, let processingTask = task as? BGProcessingTask else {
                // If self was deallocated (app being torn down) or the wrong task
                // type was delivered, mark it failed so the OS doesn't penalise
                // future launch opportunities with an "unhandled task" mark.
                task.setTaskCompleted(success: false)
                return
            }
            // Box the task once here and pass it straight through to handleTask.
            // BGTaskBox: @unchecked Sendable lets it cross the OS-thread → @MainActor
            // boundary. handleTask reuses the same box — no second wrapping needed.
            let box = BGTaskBox(processingTask)
            Task { @MainActor [weak self] in self?.handleTask(box) }
        }
    }

    // MARK: - Schedule

    /// Call this whenever the app moves to the background.
    func scheduleIfNeeded() {
        // Only schedule if there are pending cards worth processing
        let context = ModelContext(container)
        // Capture in a local constant: #Predicate captures by value and SwiftData's
        // predicate compiler only supports local-variable captures, not member access
        // expressions. Using the rawValue constant also guards against the literal
        // drifting out of sync if ProcessingState.pending.rawValue ever changes.
        let pendingRaw = ProcessingState.pending.rawValue
        let descriptor = FetchDescriptor<Flashcard>(
            predicate: #Predicate { $0.stateRawValue == pendingRaw }
        )
        let count: Int
        do {
            count = try context.fetchCount(descriptor)
        } catch {
            let desc: String = error.localizedDescription
            AppLog.background.warning("scheduleIfNeeded fetchCount failed: \(desc, privacy: .public)")
            return
        }
        guard count > 0 else { return }

        // Check for an existing pending request before submitting.
        // Re-submitting the same identifier resets `earliestBeginDate`, which can
        // repeatedly push the execution window out and delay overnight processing.
        // `getPendingTaskRequests` is async — bridge via Task without making the
        // caller async (both call sites are synchronous @MainActor contexts).
        // No [weak self] capture needed — the Task body only references static
        // members (Self.taskIdentifier) and singletons (BGTaskScheduler.shared).
        // `self` was previously captured weakly but never used, producing a
        // "value 'self' was defined but never used" warning in Swift 6.3.
        Task { @MainActor in
            let pending = await BGTaskScheduler.shared.pendingTaskRequests()
            guard !pending.contains(where: { $0.identifier == Self.taskIdentifier }) else {
                AppLog.background.info("BGProcessingTask already scheduled — skipping re-submit")
                return
            }
            let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
            request.requiresNetworkConnectivity = false
            request.requiresExternalPower = true   // only run when plugged in
            request.earliestBeginDate = Date(timeIntervalSinceNow: 60) // not sooner than 1 min
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                AppLog.background.warning("BGProcessingTask schedule failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Handler

    /// Encapsulates the mutable state shared between the processing task and the
    /// expiration handler. `BackgroundProcessor` is `@MainActor`-isolated, so this
    /// nested class inherits that isolation — both closures hop to the main actor
    /// before reading or writing. Wrapping in a class (vs. local `var` captures)
    /// prevents future regressions if Apple ever changes `expirationHandler`'s
    /// threading contract.
    private final class TaskState {
        var didComplete = false
        var processingTask: Task<Void, Never>?
    }

    private func handleTask(_ box: BGTaskBox) {
        let state = TaskState()

        // Assign expirationHandler FIRST — before scheduling or launching the
        // processing task — to eliminate the nil-handler window. BGTaskScheduler reads
        // expirationHandler on an OS thread; if expiry fires during the synchronous
        // scheduleIfNeeded call with a nil handler, the task is never marked completed,
        // penalising future launch opportunities.
        box.task.expirationHandler = {
            // expirationHandler fires on an arbitrary OS thread — hop to main actor
            // before touching the main-actor-isolated TaskState.
            Task { @MainActor in
                state.processingTask?.cancel()
                // Test-and-set: read + write in one step to prevent double-completion.
                let alreadyDone = state.didComplete
                state.didComplete = true
                guard !alreadyDone else { return }
                box.task.setTaskCompleted(success: false)
            }
        }

        // Re-schedule before starting so overnight processing chains automatically,
        // even when the OS expires this task mid-run.
        scheduleIfNeeded()

        state.processingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await processAllPending()
            // Test-and-set: prevents a race where expiration fires just as we finish.
            let alreadyDone = state.didComplete
            state.didComplete = true
            guard !alreadyDone else { return }
            // Reaching here means the expiration handler did NOT fire — we completed
            // the full processing loop normally, so success is always true.
            box.task.setTaskCompleted(success: true)
        }
    }

    // MARK: - Core processing loop

    /// Processes all pending flashcards.
    /// Inherits `@MainActor` from the enclosing class — `Flashcard` (@Model) and
    /// `ModelContext` are main-actor-bound in SwiftData. The main actor is freed
    /// cooperatively at every `await` (OCR, LLM, Task.sleep).
    func processAllPending() async {
        let context = ModelContext(container)

        let pendingRaw = ProcessingState.pending.rawValue
        var descriptor = FetchDescriptor<Flashcard>(
            predicate: #Predicate { $0.stateRawValue == pendingRaw }
        )
        // Cap at 50 per BGProcessingTask run. A typical BGTask budget (~30 s) covers
        // ≈6–8 cards at 4 s each; fetching 500+ cards into memory upfront is wasteful.
        // The next scheduled task processes the remainder automatically.
        descriptor.fetchLimit = 50

        let pendingCards: [Flashcard]
        do {
            pendingCards = try context.fetch(descriptor)
        } catch {
            let desc: String = error.localizedDescription
            AppLog.background.warning("processAllPending fetch failed: \(desc, privacy: .public)")
            return
        }

        for card in pendingCards {
            // Check for task cancellation between each card
            if Task.isCancelled { break }

            // Intentional design: background processing does NOT pass `store:`, so it
            // bypasses the free-tier gate. Background jobs run while the user sleeps —
            // interrupting with a paywall would provide no value and could lose work.
            // The free-tier limit is enforced at scan time (in the UI), not here.
            await AIEngine.shared.process(card: card, in: context)

            // Throttle: 1s gap prevents thermal issues and respects model rate limits.
            // do/catch (not try?) ensures CancellationError from the expiration handler
            // exits the loop immediately rather than continuing for one extra iteration.
            // Matches the same pattern used in AIEngine.processAll().
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                break  // Task cancelled (expiration handler or view dismiss) — stop
            }
        }
    }
}
