import SwiftUI
import FoundationModels

/// Non-blocking Liquid Glass status banner surfacing Apple Intelligence readiness.
///
/// Never hard-locks the app (manual flashcards, studying existing decks, and
/// simulator testing remain accessible), while clearly informing users when
/// Apple Intelligence is downloading, disabled in Settings, or unsupported.
struct AppleIntelligenceStatusBanner: View {

    /// Paywalls set this to explain why their purchase buttons are disabled.
    var showsPurchaseNote = false

    private var status: (icon: String, title: String, subtitle: String, tint: Color)? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.modelNotReady):
            return (
                "arrow.down.circle.fill",
                "Apple Intelligence is downloading",
                "On-device AI will process your scans automatically as soon as download completes.",
                AppColor.warning
            )
        case .unavailable(.appleIntelligenceNotEnabled):
            return (
                "cpu",
                "Enable Apple Intelligence",
                "Turn on Apple Intelligence in Settings to extract flashcards offline. Manual cards still work.",
                AppColor.brand
            )
        case .unavailable(.deviceNotEligible):
            return (
                "cpu",
                "On-device AI unavailable on this device",
                "QuizzerAI requires an Apple Intelligence–capable iPhone or iPad for automatic extraction.",
                AppColor.destructive
            )
        @unknown default:
            return nil
        }
    }

    var body: some View {
        if let info = status {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: info.icon)
                    .font(.headline)
                    .foregroundStyle(info.tint)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    // LocalizedStringKey: Text(String) would skip the string catalog.
                    Text(LocalizedStringKey(info.title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(info.subtitle))
                        .font(.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if showsPurchaseNote, case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability {
                        Text("Purchases are turned off on this device.")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(info.tint)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .liquidGlassCard(cornerRadius: 16)
        }
    }
}
