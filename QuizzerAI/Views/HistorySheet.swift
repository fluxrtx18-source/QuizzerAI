import SwiftUI
import SwiftData
import os

// MARK: - History Sheet

struct HistorySheet: View {
    // IIFE FetchDescriptor: the only way to pass `fetchLimit` to @Query while
    // keeping the property declaration inline. Limits SQLite to returning the 100
    // most-recent cards — prevents O(n) SwiftUI diffing on large libraries while
    // still covering every realistic "I need to find something I scanned" use case.
    @Query({
        var d = FetchDescriptor<Flashcard>(
            sortBy: [SortDescriptor(\Flashcard.capturedAt, order: .reverse)]
        )
        d.fetchLimit = 100
        return d
    }()) private var cards: [Flashcard]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    /// Cached day-grouped cards — rebuilt only when the `@Query` result set changes.
    @State private var cachedGroups: [(String, [Flashcard])] = []

    /// Card pending deletion confirmation. Non-nil triggers the confirmation dialog.
    @State private var cardToDelete: Flashcard?

    /// Tracks whether a save error occurred during deletion.
    @State private var deleteError: IdentifiableError?

    var body: some View {
        NavigationStack {
            ZStack {
                Color("BG").ignoresSafeArea()

                Group {
                    if cards.isEmpty {
                        emptyState
                    } else {
                        cardList
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(AppColor.brand)
                }
            }
            .onChange(of: cards, initial: true) { _, cards in
                cachedGroups = buildGroups(from: cards)
            }
            // Delete confirmation
            // iOS 26 removed .confirmationDialog(item:) — migrated to isPresented:presenting:.
            .confirmationDialog(
                "Delete Flashcard",
                isPresented: Binding(get: { cardToDelete != nil }, set: { if !$0 { cardToDelete = nil } }),
                titleVisibility: .visible,
                presenting: cardToDelete
            ) { card in
                Button("Delete", role: .destructive) {
                    deleteCard(card)
                }
                Button("Cancel", role: .cancel) {
                    cardToDelete = nil
                }
            } message: { card in
                Text("This will permanently delete \"\(card.question ?? "this flashcard")\". This action cannot be undone.")
            }
            // Error alert (follows existing app pattern)
            .alertError("Couldn't Delete Card", item: $deleteError) { _ in
                Button("OK", role: .cancel) { deleteError = nil }
            }
        }
    }

    // MARK: - Card List

    private var cardList: some View {
        List {
            ForEach(cachedGroups, id: \.0) { day, dayCards in
                Section {
                    ForEach(dayCards) { card in
                        HistoryRow(card: card)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    cardToDelete = card
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color("CardBG"))
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    Text(day)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColor.textSecondary)
                        .textCase(nil)
                }
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "clock.badge.xmark")
                .font(.system(size: 52))
                .foregroundStyle(AppColor.brand.opacity(0.45))
            Text("No scans yet")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppColor.textPrimary)
            Text("Your scan history will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Deletion

    private func deleteCard(_ card: Flashcard) {
        modelContext.delete(card)
        do {
            try modelContext.save()
            cardToDelete = nil   // only clear on success
        } catch {
            AppLog.ui.warning("HistorySheet delete failed: \(error.localizedDescription, privacy: .public)")
            deleteError = IdentifiableError(message: error.localizedDescription)
            // cardToDelete stays set so the user sees which card failed
        }
    }

    // MARK: - Day grouping

    private func buildGroups(from source: [Flashcard]) -> [(String, [Flashcard])] {
        var groups: [(String, [Flashcard])] = []
        var seen: [String: Int] = [:]

        for card in source {
            let key = relativeDay(for: card.capturedAt)
            if let idx = seen[key] {
                groups[idx].1.append(card)
            } else {
                seen[key] = groups.count
                groups.append((key, [card]))
            }
        }
        return groups.filter { !$0.1.isEmpty }
    }

    /// Groups section header: "Today", "Yesterday", or the abbreviated date
    /// (e.g. "Jan 12, 2024").
    ///
    /// `date.formatted(date: .abbreviated, time: .omitted)` replaces the
    /// static `DateFormatter` — no singleton lifecycle, locale-aware,
    /// and zero allocation for the formatter itself.
    private func relativeDay(for date: Date) -> String {
        if Calendar.current.isDateInToday(date)     { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - History Row

private struct HistoryRow: View {
    let card: Flashcard

    /// Decoded display image — nil until `loadDisplayImage()` resolves.
    /// Async decode prevents the synchronous `card.thumbnailImage` call from
    /// stalling the main thread during cold-render of a 20–30 row list
    /// (~40–90 ms aggregate stall without this, same pattern as FlashcardThumbnail).
    @State private var renderedImage: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            // Thumbnail or placeholder — async-decoded into renderedImage so
            // the main thread is free while the JPEG decode runs off-actor.
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(stateColor.opacity(0.12))
                    .frame(width: 44, height: 44)
                if let img = renderedImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(systemName: stateIcon)
                        .font(.headline)
                        .foregroundStyle(stateColor)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(card.question ?? "Processing…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1)
                Text(card.deck?.title ?? "No deck")
                    .font(.caption)
                    .foregroundStyle(AppColor.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                stateBadge
                Text(timeString)
                    .font(.caption2)
                    .foregroundStyle(AppColor.textTertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityLabel({
            switch card.state {
            case .active:  return "Flashcard: \(card.question ?? "Ready")"
            case .pending: return "Flashcard: Processing"
            case .failed:  return "Failed flashcard scan"
            }
        }())
        .accessibilityHint("Swipe left to delete")
        // Re-run on state transition (pending → active) so the thumbnail appears
        // as soon as AIEngine finishes — without waiting for the next list refresh.
        .task(id: card.state) {
            await loadDisplayImage()
        }
    }

    // MARK: - Async image load

    /// Loads the display thumbnail without blocking the main actor.
    ///
    /// Fast path (active card with cached thumbnailData): returns from NSCache in µs.
    /// Slow path (pending card, first decode): dispatches JPEG decode to a background
    /// thread, keeping the list scroll responsive during cold render.
    @MainActor
    private func loadDisplayImage() async {
        if let img = card.thumbnailImage {
            renderedImage = img
            return
        }
        guard let data = card.rawPhotoData else { return }
        let scaled: UIImage? = await Task.detached(priority: .utility) {
            guard let full = UIImage(data: data) else { return nil as UIImage? }
            return full.scaledDown(toWidth: 200)
        }.value
        guard !Task.isCancelled else { return }
        renderedImage = scaled
    }

    private var stateBadge: some View {
        Text(stateLabel)
            .font(.caption2.weight(.bold))
            .foregroundStyle(stateColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(stateColor.opacity(0.12), in: Capsule())
    }

    private var stateLabel: String {
        switch card.state {
        case .pending: "Pending"
        case .active:  "Ready"
        case .failed:  "Failed"
        }
    }

    private var stateColor: Color {
        switch card.state {
        case .pending: Color(hex: "#FF9500")
        case .active:  Color(hex: "#34C759")
        case .failed:  Color(hex: "#FF3B30")
        }
    }

    private var stateIcon: String {
        switch card.state {
        case .pending: "hourglass"
        case .active:  "checkmark"
        case .failed:  "xmark"
        }
    }

    /// Short time string (e.g. "1:30 PM").
    ///
    /// `date.formatted(date: .omitted, time: .shortened)` replaces the
    /// static `DateFormatter` — same output, no singleton, no thread-safety
    /// concerns, locale-aware out of the box.
    private var timeString: String {
        card.capturedAt.formatted(date: .omitted, time: .shortened)
    }
}
