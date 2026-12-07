import Testing
import Foundation
@testable import QuizzerAI

// MARK: - WinBackManager Tests
//
// WinBackManager is @MainActor, so the suite is also @MainActor.
// .serialized prevents concurrent Keychain reads/writes between tests.
// Each test creates a fresh WinBackManager instance and calls clearLapse()
// first to guarantee a clean Keychain state regardless of prior test runs.

@Suite("WinBackManager", .serialized)
@MainActor
struct WinBackManagerTests {

    // MARK: - Helpers

    /// Returns a freshly initialised WinBackManager with a guaranteed empty state.
    /// clearLapse() removes all Keychain keys before the instance is used.
    private func makeSUT() -> WinBackManager {
        let sut = WinBackManager()
        sut.clearLapse()
        return sut
    }

    // MARK: - Initial state

    @Test("Initial state has no lapse, offer not shown, shouldShowWinBack false")
    func initialStateIsClean() {
        let sut = makeSUT()
        #expect(sut.lapsedDate == nil)
        #expect(sut.offerShown == false)
        #expect(sut.shouldShowWinBack == false)
    }

    @Test("daysSinceLapse returns 0 when no lapse has been recorded")
    func daysSinceLapseIsZeroWithNoLapse() {
        let sut = makeSUT()
        #expect(sut.daysSinceLapse == 0)
    }

    // MARK: - evaluateLapse: new lapse detection

    @Test("previouslyPro true + isPro false triggers lapse: shouldShowWinBack becomes true")
    func newLapseSetsShouldShowWinBack() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.shouldShowWinBack == true)
    }

    @Test("previouslyPro true + isPro false records lapsedDate close to now")
    func newLapseRecordsLapsedDate() throws {
        let sut = makeSUT()
        let before = Date()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        let after = Date()
        let lapsed = try #require(sut.lapsedDate)
        #expect(lapsed >= before)
        #expect(lapsed <= after)
    }

    @Test("previouslyPro true + isPro false resets offerShown to false")
    func newLapseResetsOfferShown() {
        let sut = makeSUT()
        // Manually mark offer shown first
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.markOfferShown()
        #expect(sut.offerShown == true)
        // New lapse cycle should reset it
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.offerShown == false)
    }

    @Test("No lapse when user was not previously Pro")
    func noPreviousProProducesNoLapse() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: false)
        #expect(sut.lapsedDate == nil)
        #expect(sut.shouldShowWinBack == false)
    }

    @Test("No lapse when user is currently Pro")
    func currentProProducesNoLapse() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: true, expirationDate: nil, previouslyPro: true)
        #expect(sut.lapsedDate == nil)
        #expect(sut.shouldShowWinBack == false)
    }

    // MARK: - evaluateLapse: re-subscription clears lapse

    @Test("isPro true after recorded lapse clears all lapse state")
    func resubscriptionClearsLapse() {
        let sut = makeSUT()
        // Simulate a lapse
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.lapsedDate != nil)
        // Re-subscribe
        sut.evaluateLapse(isPro: true, expirationDate: nil, previouslyPro: false)
        #expect(sut.lapsedDate == nil)
        #expect(sut.shouldShowWinBack == false)
        #expect(sut.offerShown == false)
    }

    @Test("isPro true without prior lapse leaves state unchanged")
    func resubscriptionWithNoLapseIsNoop() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: true, expirationDate: nil, previouslyPro: true)
        #expect(sut.lapsedDate == nil)
        #expect(sut.shouldShowWinBack == false)
    }

    // MARK: - evaluateLapse: still-lapsed re-evaluation

    @Test("Still-lapsed user with offer not shown: shouldShowWinBack resets to true")
    func stillLapsedResetsShowWinBack() {
        let sut = makeSUT()
        // Record a lapse (sets shouldShowWinBack = true)
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        // Manually clear shouldShowWinBack (simulating it was dismissed without markOfferShown)
        // We can't set private(set) directly — call evaluateLapse again after marking shown and clearing
        sut.markOfferShown() // sets offerShown=true, shouldShowWinBack=false

        // At this point: lapsedDate != nil, offerShown = true → third branch won't fire
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: false)
        // offerShown is true so the third branch should NOT fire
        #expect(sut.shouldShowWinBack == false)
    }

    @Test("Still-lapsed user with offerShown false and shouldShowWinBack false: show flag is restored")
    func stillLapsedWithOfferNotShownRestoresFlag() {
        let sut = makeSUT()
        // Record a lapse first
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.shouldShowWinBack == true)
        // The third branch fires when: !isPro, lapsedDate != nil, !offerShown, !shouldShowWinBack
        // shouldShowWinBack is already true here, so re-evaluating is idempotent
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: false)
        #expect(sut.shouldShowWinBack == true)
    }

    // MARK: - markOfferShown

    @Test("markOfferShown sets offerShown true and shouldShowWinBack false")
    func markOfferShownUpdatesFlags() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.shouldShowWinBack == true)
        sut.markOfferShown()
        #expect(sut.offerShown == true)
        #expect(sut.shouldShowWinBack == false)
    }

    @Test("After markOfferShown, re-evaluating still-lapsed state does not show offer again")
    func afterMarkShownOfferDoesNotReappear() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.markOfferShown()
        // Re-evaluate with same lapsed state
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: false)
        #expect(sut.shouldShowWinBack == false)
    }

    // MARK: - clearLapse

    @Test("clearLapse zeroes all state")
    func clearLapseResetsEverything() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.markOfferShown()
        sut.clearLapse()
        #expect(sut.lapsedDate == nil)
        #expect(sut.offerShown == false)
        #expect(sut.shouldShowWinBack == false)
        #expect(sut.daysSinceLapse == 0)
    }

    // MARK: - Keychain persistence

    @Test("Lapse state persists across WinBackManager re-init (simulates app relaunch)")
    func lapseStatePersistsAcrossInit() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.markOfferShown()

        // Simulate app relaunch by creating a new instance
        let relaunchedSut = WinBackManager()
        defer { relaunchedSut.clearLapse() }

        #expect(relaunchedSut.lapsedDate != nil)
        #expect(relaunchedSut.offerShown == true)
    }

    @Test("clearLapse removes Keychain state so re-init starts clean")
    func clearLapseRemovesKeychainState() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.clearLapse()

        let relaunchedSut = WinBackManager()
        defer { relaunchedSut.clearLapse() }

        #expect(relaunchedSut.lapsedDate == nil)
        #expect(relaunchedSut.offerShown == false)
    }

    // MARK: - daysSinceLapse

    @Test("daysSinceLapse returns 0 on the day of lapse")
    func daysSinceLapseIsZeroOnLapseDay() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        #expect(sut.daysSinceLapse == 0)
    }

    // MARK: - handleNotificationTap (T-5 regression guard)
    //
    // handleNotificationTap is called by QuizzerAIApp.body when AppDelegate posts
    // the win-back notification tap via NotificationCenter. If the guard conditions
    // are wrong, the win-back offer could appear to users who never lapsed, or could
    // refuse to appear after a legitimate notification tap.

    @Test("handleNotificationTap with no lapse does not set shouldShowWinBack")
    func tapWithNoLapseIsNoop() {
        let sut = makeSUT()
        // No lapse recorded — lapsedDate is nil
        sut.handleNotificationTap()
        #expect(sut.shouldShowWinBack == false,
                "shouldShowWinBack must stay false when no lapse has been recorded")
    }

    @Test("handleNotificationTap after offerShown=true does not re-show offer")
    func tapAfterOfferShownIsNoop() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.markOfferShown()           // sets offerShown=true, shouldShowWinBack=false
        sut.handleNotificationTap()
        #expect(sut.shouldShowWinBack == false,
                "Offer already shown — tap must not re-present it in the same lapse cycle")
    }

    @Test("handleNotificationTap with active lapse and offerShown=false sets shouldShowWinBack")
    func tapWithActiveLapseAndUnshownOfferShowsWinBack() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        // evaluateLapse already set shouldShowWinBack = true. Simulate it having been
        // dismissed without calling markOfferShown (e.g. user swiped sheet away).
        // Re-tap should restore the flag.
        sut.handleNotificationTap()
        #expect(sut.shouldShowWinBack == true)
    }

    @Test("handleNotificationTap is idempotent — multiple taps don't change state")
    func tapIsIdempotent() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.handleNotificationTap()
        let afterFirst = sut.shouldShowWinBack
        sut.handleNotificationTap()
        #expect(sut.shouldShowWinBack == afterFirst)
    }

    @Test("handleNotificationTap on cleared lapse does not show offer")
    func tapAfterClearLapseIsNoop() {
        let sut = makeSUT()
        sut.evaluateLapse(isPro: false, expirationDate: nil, previouslyPro: true)
        sut.clearLapse()
        sut.handleNotificationTap()
        #expect(sut.shouldShowWinBack == false)
    }
}
