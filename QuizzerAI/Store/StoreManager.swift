import StoreKit
import Foundation
import FoundationModels
import os
// `import Observation` omitted — @Observable / @ObservationIgnored are available
// through the default module in iOS 17+. Explicit import is redundant and in the
// iOS 26 SDK can interfere with `os` module symbol resolution.

/// Centralises all purchase logic: product loading, entitlement checking,
/// the long-lived `Transaction.updates` listener, and purchase execution.
///
/// **Pure StoreKit 2:**
/// - Products are loaded via `Product.products(for:)` at launch and on demand.
/// - Entitlements are read from `Transaction.currentEntitlements` (Apple-signed JWS).
/// - Purchases go through `product.purchase()` directly.
/// - Scan pack consumables and subscription plans share the same SK2 pipeline.
/// - `AppStore.sync()` is used for "Restore Purchases".
@Observable
@MainActor
final class StoreManager {

    // MARK: - Observable State

    /// `false` only on hardware that can never run Apple Intelligence. Every paid product sells
    /// AI scanning, so purchases are refused there (App Review 2.1 / 3.1.1). Settable in tests.
    @ObservationIgnored var isAIDeviceEligible: () -> Bool = {
        if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
        return true
    }

    /// `true` when paywall CTAs must stay disabled because AI scanning cannot work on this device.
    var purchasesBlockedByAI: Bool { !isAIDeviceEligible() }

    /// `true` when the user has an active Pro entitlement.
    private(set) var isPro = false

    /// The currently active plan, or `nil` when not subscribed.
    private(set) var activePlan: ProPlan?

    /// When the current subscription expires (or renews). `nil` for lifetime / not subscribed.
    private(set) var expirationDate: Date?

    /// Loaded StoreKit `Product` objects keyed by plan — pricing, trial detection, display.
    private(set) var products: [ProPlan: Product] = [:]

    /// Loaded StoreKit `Product` objects for consumable scan packs.
    private(set) var scanPackProducts: [ScanPack: Product] = [:]

    /// `true` once the startup `loadProducts()` task has finished (regardless of whether
    /// products were actually returned). Paywall CTAs observe this to disable the "Subscribe"
    /// button during the brief window between app launch and product resolution, preventing
    /// the cold-launch race that throws `StoreError.productNotFound` on a fast tap.
    private(set) var productsReady: Bool = false

    /// Whether the yearly plan has a free trial available AND this specific user
    /// is eligible to redeem it.
    ///
    /// Combines two checks:
    /// 1. Product-level: the yearly product has an introductory free-trial offer.
    /// 2. Per-user: `userEligibleForYearlyTrial` (async-fetched via SK2's
    ///    `isEligibleForIntroOffer` after products load).
    ///
    /// Using only the product-level check would display "Start Free Trial" to
    /// lapsed subscribers who already consumed their trial, violating App Store
    /// guideline 3.1.1 (accurate purchase descriptions) and creating misleading UX.
    var yearlyTrialAvailable: Bool {
        guard let product = products[.yearly],
              let sub = product.subscription,
              let intro = sub.introductoryOffer,
              intro.paymentMode == .freeTrial
        else { return false }
        return userEligibleForYearlyTrial
    }

    /// Per-user trial eligibility for the yearly plan.
    /// Populated asynchronously in `loadProducts()` via SK2's `isEligibleForIntroOffer`.
    /// Defaults to `false` until the async check completes — CTAs show the non-trial
    /// copy during the brief load window, then update when this becomes `true`.
    private(set) var userEligibleForYearlyTrial: Bool = false

    /// `true` once the startup `refreshEntitlements()` has completed.
    ///
    /// Distinct from `productsReady` (which signals that products loaded, enabling
    /// paywall CTAs). `entitlementsReady` signals that the user's Pro/free status is
    /// known. RootView uses this to avoid briefly rendering free-tier UI for Pro
    /// subscribers during the window between `productsReady` and entitlement resolution.
    private(set) var entitlementsReady: Bool = false

    /// Human-readable trial duration (e.g. "7-day free trial", "1-month free trial").
    ///
    /// Uses `DateComponentsFormatter` for locale-aware, accurate period strings
    /// instead of multiplying by fixed month/year lengths (30 days/month is wrong
    /// for February and 31-day months; 365 days/year is wrong for leap years).
    ///
    /// Cached `DateComponentsFormatter` for locale-aware trial period strings.
    ///
    /// `private static let` — `DateComponentsFormatter` is expensive to initialise
    /// and produces identical output for every `StoreManager` instance. `static`
    /// keeps it outside the instance's `@Observable` macro expansion scope (no
    /// per-instance observation accessors generated), and amortises the one-time
    /// setup cost across the app lifetime. `static let` initialisation is
    /// inherently thread-safe per the Swift language spec.
    private static let trialPeriodFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = [.year, .month, .weekOfMonth, .day]
        return f
    }()

    var yearlyTrialLabel: String? {
        guard let product = products[.yearly],
              let sub = product.subscription,
              let intro = sub.introductoryOffer,
              intro.paymentMode == .freeTrial
        else { return nil }

        let period = intro.period
        var components = DateComponents()
        switch period.unit {
        case .day:   components.day    = period.value
        case .week:  components.day    = period.value * 7
        case .month: components.month  = period.value
        case .year:  components.year   = period.value
        @unknown default: components.day = period.value
        }

        let periodString = Self.trialPeriodFormatter.string(from: components) ?? "\(period.value) days"
        return "\(periodString) free trial"
    }

    // MARK: - Free Tier

    /// Free page scans a non-Pro user may perform (1 scan → 1–5 cards).
    /// Manual cards created in the card editor never consume this quota.
    nonisolated static let freeScanLimit = 5
    /// Alias kept so existing call sites compile; always equals `freeScanLimit`.
    nonisolated static let freeCardLimit = freeScanLimit

    private(set) var freeCardsUsed: Int
    /// Tracks whether the most recent debit drew from `bonusScansRemaining` so
    /// `refundScanSlot()` restores the exact pool that was charged.
    private var lastDebitedPoolWasBonus: Bool = false

    var freeCardsRemaining: Int { max(0, Self.freeCardLimit - freeCardsUsed) }
    var freeScansRemaining: Int { freeCardsRemaining }

    func consumeFreeCard() {
        guard !isPro else { return }
        if freeCardsUsed < Self.freeCardLimit {
            freeCardsUsed = min(freeCardsUsed + 1, Self.freeCardLimit)
            lastDebitedPoolWasBonus = false
            KeychainHelper.setInt(freeCardsUsed, forKey: UserDefaultsKeys.freeCardsUsed)
        } else if bonusScansRemaining > 0 {
            bonusScansRemaining -= 1
            lastDebitedPoolWasBonus = true
            KeychainHelper.setInt(bonusScansRemaining, forKey: UserDefaultsKeys.bonusScansRemaining)
        }
    }

    /// Refunds 1 scan credit when an on-device OCR pass fails or detects an unreadable
    /// page (< 50 chars), so blurry/blank scans never burn the user's quota.
    func refundScanSlot() {
        guard !isPro else { return }
        if lastDebitedPoolWasBonus {
            bonusScansRemaining += 1
            lastDebitedPoolWasBonus = false
            KeychainHelper.setInt(bonusScansRemaining, forKey: UserDefaultsKeys.bonusScansRemaining)
        } else if freeCardsUsed > 0 {
            freeCardsUsed = max(0, freeCardsUsed - 1)
            KeychainHelper.setInt(freeCardsUsed, forKey: UserDefaultsKeys.freeCardsUsed)
        }
        AppLog.store.info("Refunded 1 scan credit after unreadable/failed OCR")
    }

    // MARK: - Bonus Scans (Consumable Packs)

    private(set) var bonusScansRemaining: Int

    var totalScansAvailable: Int {
        isPro ? .max : freeCardsRemaining + bonusScansRemaining
    }

    var canCreateCard: Bool {
        isPro || freeCardsUsed < Self.freeCardLimit || bonusScansRemaining > 0
    }

    func creditBonusScans(_ count: Int) {
        // Guard against negative credits — a malformed consumable purchase callback or
        // a test passing -1 must not silently underflow bonusScansRemaining below zero,
        // which would make canCreateCard return false even when the user has real credits.
        guard count > 0 else {
            AppLog.store.warning("creditBonusScans called with non-positive count (\(count, privacy: .public)) — ignored")
            return
        }
        bonusScansRemaining += count
        KeychainHelper.setInt(bonusScansRemaining, forKey: UserDefaultsKeys.bonusScansRemaining)
    }

    // MARK: - Private

    /// Called on the main actor whenever `isPro` or `expirationDate` changes.
    ///
    /// Marked `@MainActor` on both the property and the closure type so the Swift
    /// compiler enforces that assignments can only happen from main-actor-isolated
    /// code — preventing a future off-actor write that would silently race with the
    /// `refreshEntitlements()` call site (also `@MainActor`).
    /// `@ObservationIgnored` is intentionally removed: the closure itself is not a
    /// UI dependency, but participating in observation costs nothing here and removes
    /// the risk of a future reader expecting `@ObservationIgnored` to mean "safe to
    /// write from any thread".
    @MainActor var onEntitlementChange: (@MainActor (Bool, Date?, Bool) -> Void)?

    /// Retains the long-lived task draining `Transaction.updates`.
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    /// Retains the startup task that loads products + refreshes entitlements on
    /// init. Stored so `deinit` can cancel it when the object is deallocated,
    /// preventing a detached Task from outliving its owner (e.g. in tests).
    @ObservationIgnored private var startupTask: Task<Void, Never>?

    // MARK: - Init / Deinit

    // `@MainActor` is explicit so Swift can verify isolation at the call site.
    // Without it, construction from a non-main context (e.g. test harness, preview)
    // would allow `freeCardsUsed` / `bonusScansRemaining` writes to race against
    // the `@MainActor`-isolated mutations that follow them in `updatesTask`.
    @MainActor
    init() {
        if let keychainValue = KeychainHelper.getInt(forKey: UserDefaultsKeys.freeCardsUsed) {
            self.freeCardsUsed = keychainValue
        } else {
            let legacyValue = UserDefaults.standard.integer(forKey: UserDefaultsKeys.freeCardsUsed)
            self.freeCardsUsed = legacyValue
            if legacyValue > 0 {
                KeychainHelper.setInt(legacyValue, forKey: UserDefaultsKeys.freeCardsUsed)
            }
            // Remove the legacy value so a UserDefaults editor cannot reset the
            // counter to 0, delete the Keychain entry, and replay this migration path
            // to fraudulently recover free card credits.
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.freeCardsUsed)
        }
        // Mirror the freeCardsUsed migration pattern: if a legacy UserDefaults value
        // exists from a version before Keychain storage, copy it to Keychain once and
        // remove it. Without this, users who purchased scan packs before the Keychain
        // migration was introduced would silently lose their remaining bonus scans.
        if let keychainBonus = KeychainHelper.getInt(forKey: UserDefaultsKeys.bonusScansRemaining) {
            self.bonusScansRemaining = keychainBonus
        } else {
            let legacyBonus = UserDefaults.standard.integer(forKey: UserDefaultsKeys.bonusScansRemaining)
            self.bonusScansRemaining = legacyBonus
            if legacyBonus > 0 {
                KeychainHelper.setInt(legacyBonus, forKey: UserDefaultsKeys.bonusScansRemaining)
            }
            UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.bonusScansRemaining)
        }

        // Transaction.updates listener — handles two transaction classes:
        //   1. Consumable scan packs: credit BEFORE finish (SK2 never re-delivers a
        //      finished consumable; crediting first means a crash before finish() causes
        //      a harmless duplicate delivery on next launch, not a lost purchase).
        //   2. Subscription renewals / new purchases: finish, then refresh entitlements.
        //      With pure SK2 there is no server-propagation lag — currentEntitlements
        //      reflects the verified transaction immediately after finish(), so calling
        //      refreshEntitlements() directly is safe.
        //
        // @MainActor annotation is required: creditBonusScans and refreshEntitlements
        // are both @MainActor-isolated.
        updatesTask = Task { @MainActor [weak self] in
            for await result in Transaction.updates {
                guard let self else { break }
                switch result {
                case .verified(let tx):
                    if let pack = ScanPack.allCases.first(where: { $0.productID == tx.productID }) {
                        creditBonusScans(pack.scanCount)
                        await tx.finish()
                    } else if ProPlan.allCases.contains(where: { $0.productID == tx.productID }) {
                        await tx.finish()
                        await refreshEntitlements()
                    } else {
                        await tx.finish()
                    }
                case .unverified(_, let error):
                    // Do NOT finish unverified transactions — they remain in the queue and
                    // will be re-delivered. Finishing them permanently removes them, which
                    // would lose a purchase if verification failed due to clock skew or
                    // a temporary certificate propagation delay.
                    AppLog.store.warning("Unverified transaction in updates (not finished): \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        startupTask = Task { @MainActor in
            await loadProducts()
            // productsReady must be set BEFORE refreshEntitlements so paywall CTAs
            // unlock in the same UI pass. Splitting the two flags prevents a flicker
            // where Pro subscribers briefly see free-tier UI:
            //   productsReady  = true  → paywall CTAs unlock (no cold-launch race)
            //   refreshEntitlements()  → isPro resolved
            //   entitlementsReady = true → RootView can safely render Pro/Free branch
            productsReady = true
            await refreshEntitlements()
            entitlementsReady = true
        }
    }

    deinit {
        updatesTask?.cancel()
        startupTask?.cancel()
    }

    // MARK: - Product Loading

    /// Loads StoreKit products for all plans and scan packs.
    func loadProducts() async {
        let planIDs = Set(ProPlan.allCases.map(\.productID))
        let packIDs = Set(ScanPack.allCases.map(\.productID))
        do {
            let fetched = try await Product.products(for: planIDs.union(packIDs))
            for product in fetched {
                if let plan = ProPlan.allCases.first(where: { $0.productID == product.id }) {
                    products[plan] = product
                } else if let pack = ScanPack.allCases.first(where: { $0.productID == product.id }) {
                    scanPackProducts[pack] = product
                }
            }
            let planCount = products.count
            let packCount = scanPackProducts.count
            AppLog.store.info("StoreKit: loaded \(fetched.count, privacy: .public) products (\(planCount, privacy: .public) plans, \(packCount, privacy: .public) packs)")

            // Zero products without an error means the StoreKit sandbox has no catalog —
            // most commonly a bad or missing scheme StoreKit configuration path, or running
            // on a real device without App Store Connect sandbox products configured.
            // Log at warning level so Console.app / Xcode's output highlight it immediately.
            if fetched.isEmpty {
                let requestedIDs = planIDs.union(packIDs).sorted().joined(separator: ", ")
                AppLog.store.warning("StoreKit: 0 products returned for IDs [\(requestedIDs, privacy: .public)] — check scheme Run→Options→StoreKit Configuration or App Store Connect sandbox")
            }
        } catch {
            AppLog.store.warning("StoreKit loadProducts failed: \(error.localizedDescription, privacy: .public)")
        }

        // Per-user intro offer eligibility check (async SK2 API).
        // Must run AFTER the products dictionary is populated above.
        // `isEligibleForIntroOffer` returns false when the user has already redeemed
        // a free trial for this product — critical for win-back flows and lapsed subscribers.
        if let sub = products[.yearly]?.subscription {
            userEligibleForYearlyTrial = await sub.isEligibleForIntroOffer
            AppLog.store.info("StoreKit: yearly trial eligible = \(self.userEligibleForYearlyTrial, privacy: .public)")
        }
    }

    // MARK: - Entitlement Check

    /// Reads current entitlements from `Transaction.currentEntitlements` (Apple-signed JWS).
    ///
    /// This is the single source of truth — no third-party backend involved.
    /// Called at launch, after every purchase, after every restore, and when
    /// `Transaction.updates` delivers a background renewal.
    func refreshEntitlements() async {
        var hasActive    = false
        var detectedPlan: ProPlan?
        var detectedExp:  Date?

        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let tx) where tx.revocationDate == nil:
                hasActive = true
                if detectedPlan == nil {
                    detectedPlan = ProPlan.allCases.first { $0.productID == tx.productID }
                    detectedExp  = tx.expirationDate
                }
            case .verified:
                break   // revoked — do not count as active
            case .unverified(_, let error):
                AppLog.store.warning("Unverified entitlement (skipped): \(error.localizedDescription, privacy: .public)")
            }
        }

        // Lifetime purchases are NonConsumable — they do not appear in
        // currentEntitlements on all OS versions. Check via Transaction.latest as a
        // belt-and-suspenders fallback.
        if !hasActive {
            if let result = await Transaction.latest(for: ProPlan.lifetime.productID) {
                switch result {
                case .verified(let tx) where tx.revocationDate == nil:
                    hasActive    = true
                    detectedPlan = .lifetime
                default: break
                }
            }
        }

        let wasPro = isPro
        isPro            = hasActive
        activePlan       = hasActive ? detectedPlan : nil
        expirationDate   = hasActive ? detectedExp  : nil
        onEntitlementChange?(isPro, expirationDate, wasPro)
    }

    // MARK: - Purchase

    enum PurchaseOutcome {
        case success
        case pending
        case cancelled
    }

    /// Purchases a subscription plan via StoreKit 2.
    func purchase(_ plan: ProPlan) async throws -> PurchaseOutcome {
        // Await the startup loading task before checking the products cache. Without this
        // guard, a cold-launch tap (before loadProducts() returns) always hits
        // products[plan] == nil and throws productNotFound even though products will be
        // available once startup completes. No-op if startupTask is already done.
        guard !purchasesBlockedByAI else { throw StoreError.aiDeviceNotEligible }
        await startupTask?.value
        guard let product = products[plan] else { throw StoreError.productNotFound }

        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let tx):
                // Finish the transaction BEFORE refreshing entitlements so that
                // currentEntitlements reflects the new transaction on the next read.
                await tx.finish()
                await refreshEntitlements()
                return .success
            case .unverified(_, let error):
                // Do NOT finish unverified transactions — StoreKit re-delivers them.
                // Finishing before throw would permanently lose the purchase.
                throw StoreError.verificationFailed(error)
            }
        case .pending:       return .pending
        case .userCancelled: return .cancelled
        @unknown default:    return .cancelled
        }
    }

    // MARK: - Scan Pack Purchase

    func purchaseScanPack(_ pack: ScanPack) async throws -> PurchaseOutcome {
        guard !purchasesBlockedByAI else { throw StoreError.aiDeviceNotEligible }
        await startupTask?.value
        guard let product = scanPackProducts[pack] else {
            throw StoreError.productNotFound
        }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let tx):
                // Credit BEFORE finish — StoreKit 2 never re-delivers a finished
                // consumable. A crash between finish() and creditBonusScans() would
                // permanently lose the purchase. Crediting first means a crash before
                // finish() causes a harmless duplicate delivery on next launch.
                creditBonusScans(pack.scanCount)
                await tx.finish()
                return .success
            case .unverified(_, let error):
                // Do NOT finish unverified consumable transactions — StoreKit 2 will
                // never re-deliver a finished consumable. Leave it unfinished so it is
                // re-delivered on the next launch and can be re-verified then.
                throw StoreError.verificationFailed(error)
            }
        case .pending:       return .pending
        case .userCancelled: return .cancelled
        @unknown default:    return .cancelled
        }
    }

    // MARK: - Restore Purchases

    private(set) var restoreError: String?

    func restorePurchases() async {
        restoreError = nil
        do {
            // AppStore.sync() contacts Apple servers, re-delivers any unfinished
            // transactions through Transaction.updates, and is the SK2-native equivalent
            // of the legacy SKPaymentQueue.restoreCompletedTransactions().
            try await AppStore.sync()
        } catch {
            restoreError = "Could not reach the App Store. Check your connection and try again."
            AppLog.store.warning("AppStore.sync() failed: \(error.localizedDescription, privacy: .public)")
        }
        // Refresh regardless of sync result — the user may have existing entitlements
        // that are already in currentEntitlements even without a network round-trip.
        await refreshEntitlements()
    }

    // MARK: - Display Price Helpers

    func displayPrice(for plan: ProPlan) -> String {
        products[plan]?.displayPrice ?? plan.fallbackPrice
    }

    func weeklyEquivalentPrice(for plan: ProPlan) -> String {
        guard let product = products[plan] else { return plan.fallbackPricePerWeek }
        switch plan {
        case .yearly:
            let weekly = product.price / 52
            return "\(weekly.formatted(product.priceFormatStyle))/week"
        case .weekly:
            return "\(product.displayPrice)/week"
        case .lifetime:
            return "Pay once"
        }
    }

    func subtitle(for plan: ProPlan) -> String {
        switch plan {
        case .yearly:
            let price = products[plan]?.displayPrice ?? "$49.99"
            if yearlyTrialAvailable, let label = yearlyTrialLabel {
                return "\(label), then \(price)/year"
            }
            return price + "/year"
        case .weekly:
            return (products[plan]?.displayPrice ?? "$4.99") + "/week"
        case .lifetime:
            return (products[plan]?.displayPrice ?? "$109.99") + " one-time"
        }
    }

    func savingsBadge(for plan: ProPlan) -> String? {
        switch plan {
        case .lifetime: return "BEST VALUE"
        case .weekly:   return nil
        case .yearly:   break
        }
        guard let yearlyProduct = products[.yearly],
              let weeklyProduct = products[.weekly]
        else { return plan.fallbackSavingsBadge }
        let weeklyAnnualised = weeklyProduct.price * 52
        guard weeklyAnnualised > 0 else { return plan.fallbackSavingsBadge }
        let fraction = (weeklyAnnualised - yearlyProduct.price) / weeklyAnnualised
        let percent  = Int((Double(truncating: fraction as NSDecimalNumber) * 100).rounded())
        guard percent > 0 else { return nil }
        return "SAVE \(percent)%"
    }

    func absoluteYearlySavings() -> String? {
        guard let yearlyProduct = products[.yearly],
              let weeklyProduct = products[.weekly]
        else { return nil }
        let savings = weeklyProduct.price * 52 - yearlyProduct.price
        guard savings > 0 else { return nil }
        return savings.formatted(yearlyProduct.priceFormatStyle)
    }

    // MARK: - Scan Pack Display Helpers

    func displayPrice(for pack: ScanPack) -> String {
        scanPackProducts[pack]?.displayPrice ?? pack.fallbackPrice
    }

    func pricePerScan(for pack: ScanPack) -> String {
        guard let product = scanPackProducts[pack] else { return pack.fallbackPricePerScan }
        let perScan = product.price / Decimal(pack.scanCount)
        return "\(perScan.formatted(product.priceFormatStyle))/scan"
    }
}

// MARK: - Scan Slot API

/// Opaque capability token returned by `requestScanSlot()`.
///
/// Its existence proves the free-tier gate passed at the moment of the call.
/// `fileprivate init()` means only `StoreManager` can create one — callers
/// outside this file cannot forge a token to bypass the gate.
///
/// **Intended call-site contract:**
/// ```swift
/// let token = try store.requestScanSlot()   // 1. gate check
/// // ... scanning / OCR / insert ...
/// try modelContext.save()                    // 2. confirm persistence
/// store.consumeSlot(token)                   // 3. debit counter after success
/// ```
/// If the save fails, discard the token without calling `consumeSlot` — the
/// counter stays intact and the user's quota is not wasted.
struct ScanToken {
    fileprivate init() {}
}

extension StoreManager {

    /// Checks the free-tier quota and returns a `ScanToken` if the user may
    /// create a card. Throws `StoreError.scanLimitReached` when the limit is
    /// exhausted and `isPro` is false.
    ///
    /// Pro users always succeed — `canCreateCard` returns `true` for them
    /// regardless of counters, so `requestScanSlot()` never throws for Pro.
    func requestScanSlot() throws -> ScanToken {
        guard canCreateCard else { throw StoreError.scanLimitReached }
        return ScanToken()
    }

    /// Debits the free-card counter after a confirmed successful save.
    ///
    /// Call this with the token obtained from `requestScanSlot()` only after
    /// `modelContext.save()` succeeds — consuming before a confirmed save
    /// wastes quota if the write fails and the card is never persisted.
    func consumeSlot(_ token: ScanToken) {
        consumeFreeCard()
    }
}

// MARK: - Store Error

enum StoreError: LocalizedError {
    case productNotFound
    case verificationFailed(Error)
    /// Thrown by `requestScanSlot()` when the user has exhausted their 5
    /// free page scans and has no bonus scans remaining. The caller should surface
    /// the paywall instead of attempting to create or process the card.
    case scanLimitReached
    /// Thrown by `purchase(_:)` / `purchaseScanPack(_:)` on hardware without Apple Intelligence.
    case aiDeviceNotEligible

    var errorDescription: String? {
        switch self {
        case .productNotFound:
            return "Product not available. Please try again later."
        case .verificationFailed(let error):
            return "Purchase could not be verified: \(error.localizedDescription)"
        case .scanLimitReached:
            return "You've used all 5 free page scans. Upgrade to Pro for unlimited scans."
        case .aiDeviceNotEligible:
            return String(localized: "Purchases are turned off on this device.")
        }
    }
}
