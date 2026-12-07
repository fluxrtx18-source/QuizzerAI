import Testing
@testable import QuizzerAI

// MARK: - ScanPack Tests
//
// ScanPack defines the consumable in-app purchase products for bonus scan credits.
// Regressions here (wrong product ID, wrong count, missing badge) would cause:
//   • Wrong product ID → StoreKit purchase silently fails / App Store Connect mismatch
//   • Wrong scanCount  → User credited incorrect number of scans after purchase
//   • Missing savings badge → Lost upsell signal on the large pack
//
// Note: consumable transactions are NOT replayed by Transaction.currentEntitlements,
// so a product-ID mismatch cannot be corrected after the fact — the user's scans
// are gone. These tests guard the constants that feed into the StoreKit requests.

@Suite("ScanPack")
struct ScanPackTests {

    // MARK: - CaseIterable / Identifiable

    @Test("ScanPack has exactly 2 cases — small and large")
    func exactlyTwoCases() {
        #expect(ScanPack.allCases.count == 2)
    }

    @Test("id equals rawValue for all packs (Identifiable conformance)")
    func idEqualsRawValue() {
        for pack in ScanPack.allCases {
            #expect(pack.id == pack.rawValue,
                    "\(pack) — id must equal rawValue")
        }
    }

    // MARK: - Product IDs
    //
    // Product IDs must match App Store Connect exactly (case-sensitive).
    // A typo here causes a SKError.invalidOfferIdentifier at runtime with no
    // visible feedback to the user during the purchase flow.

    @Test("All product IDs are non-empty")
    func productIDsAreNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.productID.isEmpty,
                    "\(pack).productID must not be empty")
        }
    }

    @Test("Product IDs are unique — no two packs share the same product ID")
    func productIDsAreUnique() {
        let ids = ScanPack.allCases.map(\.productID)
        #expect(Set(ids).count == ids.count,
                "Duplicate product IDs would cause the wrong pack to be credited")
    }

    @Test("Product IDs contain no whitespace (App Store Connect is whitespace-sensitive)")
    func productIDsContainNoWhitespace() {
        for pack in ScanPack.allCases {
            #expect(!pack.productID.contains { $0.isWhitespace },
                    "'\(pack.productID)' must not contain whitespace characters")
        }
    }

    @Test("small pack product ID is 'com.quizzerai.scanpack.10'")
    func smallProductID() {
        #expect(ScanPack.small.productID == "com.quizzerai.scanpack.10")
    }

    @Test("large pack product ID is 'com.quizzerai.scanpack.50'")
    func largeProductID() {
        #expect(ScanPack.large.productID == "com.quizzerai.scanpack.50")
    }

    // MARK: - scanCount
    //
    // scanCount is added to `bonusScansRemaining` in StoreManager after a successful
    // purchase. An off-by-one or transposed pack would silently over- or under-credit.

    @Test("scanCount is positive for all packs")
    func scanCountIsPositiveForAllPacks() {
        for pack in ScanPack.allCases {
            #expect(pack.scanCount > 0,
                    "\(pack).scanCount must be > 0")
        }
    }

    @Test("small pack provides exactly 10 scans")
    func smallScanCountIsTen() {
        #expect(ScanPack.small.scanCount == 10)
    }

    @Test("large pack provides exactly 50 scans")
    func largeScanCountIsFifty() {
        #expect(ScanPack.large.scanCount == 50)
    }

    @Test("large pack provides more scans than small pack")
    func largeProvidesMoreScansThanSmall() {
        #expect(ScanPack.large.scanCount > ScanPack.small.scanCount,
                "Large pack must always offer more scans than small pack")
    }

    // MARK: - Fallback prices
    //
    // Fallback prices are shown in the UI before StoreKit finishes loading products.
    // An empty string leaves the price label blank — a confusing UX at the critical
    // moment the user is deciding whether to purchase.

    @Test("fallbackPrice is non-empty for all packs")
    func fallbackPriceIsNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.fallbackPrice.isEmpty,
                    "\(pack).fallbackPrice must not be empty")
        }
    }

    @Test("fallbackPricePerScan is non-empty for all packs")
    func fallbackPricePerScanIsNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.fallbackPricePerScan.isEmpty,
                    "\(pack).fallbackPricePerScan must not be empty")
        }
    }

    // MARK: - savingsBadge
    //
    // The savings badge is the primary upsell signal for the large pack.
    // It is intentionally nil for the small pack (no upsell from small → nothing).

    @Test("small pack has no savings badge (nil) — upsell only applies to the large pack")
    func smallHasNoSavingsBadge() {
        #expect(ScanPack.small.savingsBadge == nil,
                "small.savingsBadge must be nil — it is the entry-level option")
    }

    @Test("large pack has a non-nil, non-empty savings badge")
    func largeHasNonEmptySavingsBadge() {
        let badge = ScanPack.large.savingsBadge
        #expect(badge != nil, "large.savingsBadge must not be nil")
        #expect(!(badge ?? "").isEmpty, "large.savingsBadge must not be an empty string")
    }

    // MARK: - Display strings
    //
    // Empty display strings surface as blank labels in ScanPackSheet and
    // PaywallVariantB — no crash, but visible to users during purchase.

    @Test("title is non-empty for all packs")
    func titleIsNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.title.isEmpty, "\(pack).title must not be empty")
        }
    }

    @Test("subtitle is non-empty for all packs")
    func subtitleIsNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.subtitle.isEmpty, "\(pack).subtitle must not be empty")
        }
    }

    @Test("emoji is non-empty for all packs")
    func emojiIsNonEmpty() {
        for pack in ScanPack.allCases {
            #expect(!pack.emoji.isEmpty, "\(pack).emoji must not be empty")
        }
    }

    // MARK: - Parameterised completeness check

    @Test("Each pack has a non-empty productID, positive scanCount, and non-empty fallbackPrice",
          arguments: ScanPack.allCases)
    func allPacksHaveEssentialProperties(pack: ScanPack) {
        #expect(!pack.productID.isEmpty)
        #expect(pack.scanCount > 0)
        #expect(!pack.fallbackPrice.isEmpty)
        #expect(!pack.fallbackPricePerScan.isEmpty)
        #expect(!pack.title.isEmpty)
        #expect(!pack.emoji.isEmpty)
    }
}
