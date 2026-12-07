import SwiftUI
import SwiftData
import os

/// Human-in-the-loop post-scan review drawer.
/// Presents the 1–5 flashcards Nori extracted from a scanned page so the user can
/// keep/uncheck individual cards, quick-edit any card via `CardEditorSheet`,
/// or discard the batch before finalizing into their deck.
struct ScanReviewSheet: View {
    let cards: [Flashcard]
    let deckTitle: String
    var onFinished: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIDs: Set<UUID>
    @State private var editingCard: Flashcard? = nil

    init(cards: [Flashcard], deckTitle: String, onFinished: @escaping () -> Void) {
        self.cards = cards
        self.deckTitle = deckTitle
        self.onFinished = onFinished
        self._selectedIDs = State(initialValue: Set(cards.map(\.id)))
    }

    private var selectedCount: Int { selectedIDs.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Header summary strip
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppColor.brand)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Review Extracted Cards")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColor.textPrimary)
                        Text("Uncheck any card you don't want in \(deckTitle).")
                            .font(.caption)
                            .foregroundStyle(AppColor.textMuted)
                    }

                    Spacer()

                    Button {
                        if selectedIDs.count == cards.count {
                            selectedIDs.removeAll()
                        } else {
                            selectedIDs = Set(cards.map(\.id))
                        }
                    } label: {
                        Text(selectedIDs.count == cards.count ? "Deselect All" : "Select All")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColor.brand)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)

                Divider().opacity(0.4)

                // Extracted card list
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(cards) { card in
                            ReviewDraftRow(
                                card: card,
                                isSelected: selectedIDs.contains(card.id),
                                onToggle: { toggle(card.id) },
                                onEdit: { editingCard = card }
                            )
                        }
                    }
                    .padding(16)
                }

                // Bottom sticky CTA bar
                VStack(spacing: 0) {
                    Divider().opacity(0.4)
                    Button(action: finalizeSelection) {
                        Text(selectedCount == 0
                             ? "Discard All Cards"
                             : "Keep \(selectedCount) of \(cards.count) Cards")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(selectedCount == 0 ? .white : AppColor.onBrand)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                selectedCount == 0 ? AppColor.destructive : AppColor.brand,
                                in: Capsule()
                            )
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(.ultraThinMaterial)
                }
            }
            .background(Color("BG").ignoresSafeArea())
            .navigationTitle("Scan Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        discardAll()
                    }
                }
            }
            .sheet(item: $editingCard) { card in
                CardEditorSheet(mode: .edit(card))
            }
        }
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: selectedIDs)
    }

    // MARK: - Actions

    private func toggle(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func finalizeSelection() {
        for card in cards where !selectedIDs.contains(card.id) {
            modelContext.delete(card)
        }
        do {
            try modelContext.save()
        } catch {
            AppLog.ui.warning("ScanReviewSheet finalize save failed: \(error.localizedDescription, privacy: .public)")
        }
        dismiss()
        onFinished()
    }

    private func discardAll() {
        for card in cards {
            modelContext.delete(card)
        }
        do {
            try modelContext.save()
        } catch {
            AppLog.ui.warning("ScanReviewSheet discard save failed: \(error.localizedDescription, privacy: .public)")
        }
        dismiss()
        onFinished()
    }
}

// MARK: - Individual Draft Row

private struct ReviewDraftRow: View {
    let card: Flashcard
    let isSelected: Bool
    let onToggle: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isSelected ? AppColor.brand : AppColor.textMuted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSelected ? "Deselect card" : "Select card")

            VStack(alignment: .leading, spacing: 6) {
                Text(card.question ?? "Untitled Question")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(card.answer ?? "")
                    .font(.footnote)
                    .foregroundStyle(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if let difficulty = card.difficulty {
                        Label("Lvl \(difficulty)", systemImage: "gauge.with.dots.needle.33percent")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppColor.brand)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(AppColor.brand.opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppColor.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 16)
        .opacity(isSelected ? 1.0 : 0.55)
        .animation(.easeInOut(duration: 0.18), value: isSelected)
    }
}
