import Foundation

// MARK: - Scan Pack Model

/// Consumable in-app purchases that add bonus scan credits.
///
/// Unlike `ProPlan` subscriptions (which unlock unlimited access), scan packs
/// give a fixed number of additional scans that are consumed one-by-one.
/// This serves users who want more scans without committing to a subscription.
///
/// **StoreKit 2 note:** Consumable transactions must be `finish()`-ed
/// immediately after crediting the user — they are NOT replayed by
/// `Transaction.currentEntitlements` on subsequent launches.
enum ScanPack: String, CaseIterable, Identifiable {
    case small   // 10 extra scans
    case large   // 50 extra scans

    var id: String { rawValue }

    // MARK: - Product IDs

    /// App Store Connect product identifier — must match exactly.
    var productID: String {
        switch self {
        case .small: "com.quizzerai.scanpack.10"
        case .large: "com.quizzerai.scanpack.50"
        }
    }

    // MARK: - Credits

    /// Number of bonus scans granted upon purchase.
    var scanCount: Int {
        switch self {
        case .small: 10
        case .large: 50
        }
    }

    // MARK: - Display

    var title: String {
        switch self {
        case .small: "10 Scan Pack"
        case .large: "50 Scan Pack"
        }
    }

    var subtitle: String {
        switch self {
        case .small: "Perfect for a quick top-up"
        case .large: "Best value — scan an entire textbook"
        }
    }

    var emoji: String {
        switch self {
        case .small: "📄"
        case .large: "📚"
        }
    }

    // MARK: - Fallback Prices (shown before StoreKit loads)

    var fallbackPrice: String {
        switch self {
        case .small: "$1.99"
        case .large: "$6.99"
        }
    }

    var fallbackPricePerScan: String {
        switch self {
        case .small: "$0.20/scan"
        case .large: "$0.14/scan"
        }
    }

    /// Savings badge for the large pack vs buying multiple small packs.
    var savingsBadge: String? {
        switch self {
        case .small: nil
        case .large: "SAVE 30%"
        }
    }
}
