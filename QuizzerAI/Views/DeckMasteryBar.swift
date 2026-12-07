import SwiftUI

/// Compact 3-segment SM-2 memory health bar showing Mastered (green),
/// Learning (orange), and New (neutral) proportions for a deck.
struct DeckMasteryBar: View {
    let stats: DeckMasteryStats

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 3-segment capsule bar
            GeometryReader { geo in
                let totalW = geo.size.width
                let masteredW = totalW * stats.masteredFraction
                let learningW = totalW * stats.learningFraction

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppColor.separator)

                    HStack(spacing: 0) {
                        if masteredW > 0 {
                            Rectangle()
                                .fill(AppColor.success)
                                .frame(width: masteredW)
                        }
                        if learningW > 0 {
                            Rectangle()
                                .fill(AppColor.warning)
                                .frame(width: learningW)
                        }
                        Spacer(minLength: 0)
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 7)
            .accessibilityHidden(true)

            // Compact legend
            HStack(spacing: 12) {
                legendDot(color: AppColor.success, label: "Mastered", count: stats.masteredCount)
                legendDot(color: AppColor.warning, label: "Learning", count: stats.learningCount)
                legendDot(color: AppColor.separator, label: "New", count: stats.newCount)
                Spacer()
                Text("\(stats.masteredPercent)%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(stats.masteredPercent > 0 ? AppColor.success : AppColor.textMuted)
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory health: \(stats.masteredPercent) percent mastered, \(stats.learningCount) learning, \(stats.newCount) new")
    }

    private func legendDot(color: Color, label: LocalizedStringKey, count: Int) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppColor.textMuted)
            Text("\(count)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(AppColor.textPrimary)
        }
    }
}
