import SwiftUI
import FoundationModels

/// Non-blocking Liquid Glass status banner surfacing Apple Intelligence readiness.
///
/// Never hard-locks the app (manual flashcards, studying existing decks, and
/// simulator testing remain accessible), while clearly informing users when
/// Apple Intelligence is downloading, disabled in Settings, or unsupported.
struct AppleIntelligenceStatusBanner: View {

    private var status: (icon: String, title: String, subtitle: String, tint: Color)? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.modelNotReady):
            return (
                "arrow.down.circle.fill",
                "Apple Intelligence is downloading",
                "On-device AI will process your scans automatically as soon as download completes.",
                Color(hex: "#F59E0B")
            )
        case .unavailable(.appleIntelligenceNotEnabled):
            return (
                "sparkles",
                "Enable Apple Intelligence",
                "Turn on Apple Intelligence in Settings to extract flashcards offline. Manual cards still work.",
                AppColor.brand
            )
        case .unavailable(.deviceNotEligible):
            return (
                "cpu",
                "On-device AI unavailable on this device",
                "QuizzerAI requires an Apple Intelligence–capable iPhone or iPad for automatic extraction.",
                Color(hex: "#EF4444")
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
                    Text(info.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(info.subtitle)
                        .font(.caption)
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .liquidGlassCard(cornerRadius: 16)
        }
    }
}
