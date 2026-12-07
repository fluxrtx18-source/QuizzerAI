import Foundation

// MARK: - Pro Plan Model

enum ProPlan: String, CaseIterable, Identifiable {
    case yearly
    case weekly
    case lifetime

    var id: String { rawValue }

    /// Plans shown on the subscription paywall (excludes lifetime).
    static var subscriptionPlans: [ProPlan] { [.yearly, .weekly] }

    // MARK: Display

    var title: String {
        switch self {
        case .yearly: "Unlimited Yearly"
        case .weekly: "Unlimited Weekly"
        case .lifetime: "Unlimited Lifetime"
        }
    }

    /// App Store Connect product identifier — must match exactly.
    var productID: String {
        switch self {
        case .yearly:   "com.quizzerai.sub.yearly"
        case .weekly:   "com.quizzerai.sub.weekly"
        case .lifetime: "com.quizzerai.pro.lifetime"
        }
    }

    /// Hardcoded savings badge shown before StoreKit products finish loading.
    /// Once products load, `StoreManager.savingsBadge(for:)` takes over with
    /// a value computed from live `Product.price` — accurate for all regions.
    var fallbackSavingsBadge: String? {
        switch self {
        case .yearly: "SAVE 68%"
        case .weekly: nil
        case .lifetime: "BEST VALUE"
        }
    }

    // MARK: StoreKit fallbacks

    /// Computed fallback price shown before StoreKit products finish loading.
    /// Derived from `billingCost` so a price-tier change in App Store Connect only
    /// requires updating `billingCost` — this string stays in sync automatically.
    /// Once products load, `StoreManager.displayPrice(for:)` takes over.
    var fallbackPrice: String {
        let amount = billingCost.formatted(.number.precision(.fractionLength(2)))
        switch self {
        case .yearly:   return "$\(amount)/year"
        case .weekly:   return "$\(amount)/week"
        case .lifetime: return "$\(amount)"
        }
    }

    /// Computed per-week equivalent shown before StoreKit products finish loading.
    /// Derived from `weeklyEquivalent` for the same single-source-of-truth reason.
    var fallbackPricePerWeek: String {
        switch self {
        case .lifetime: return "Pay once"   // not a recurring plan
        default:        return "$\(weeklyEquivalent.formatted(.number.precision(.fractionLength(2))))/week"
        }
    }

    // MARK: Raw values (used by fallback display strings + tests)

    /// Actual cost charged per billing cycle (USD fallback values).
    ///
    /// ⚠️ WARNING: These are hardcoded USD prices that MUST be kept in sync with
    /// App Store Connect whenever prices are changed. They are used for savings
    /// calculations and weekly-equivalent comparisons in the paywall UI.
    /// StoreKit 2 `product.price` / `product.displayPrice` are the authoritative
    /// source for all purchase-facing strings — these values are UI-only.
    var billingCost: Double {
        switch self {
        case .yearly: 49.99
        case .weekly: 2.99
        case .lifetime: 109.99
        }
    }

    /// Equivalent weekly cost for comparison.
    var weeklyEquivalent: Double {
        switch self {
        case .yearly: billingCost / 52.0
        case .weekly: billingCost
        case .lifetime: 0   // not subscription-based
        }
    }

}
