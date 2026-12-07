import SwiftUI
import SwiftData

/// Shows all Decks belonging to a StudyClass.
struct ClassDetailView: View {
    let studyClass: StudyClass
    @Environment(\.modelContext) private var modelContext

    @State private var showAddDeck = false
    @State private var newDeckTitle = ""
    @State private var createError: IdentifiableError?
    @State private var sortedDecks: [Deck] = []
    @State private var deckToDelete: Deck?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color("BG").ignoresSafeArea()

            Group {
                if studyClass.decks.isEmpty {
                    emptyState
                } else {
                    deckList
                }
            }

            addButton
        }
        .navigationTitle(studyClass.name)
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: Deck.self) { deck in
            DeckGridView(deck: deck)
        }
        .sheet(isPresented: $showAddDeck) {
            addDeckSheet
        }
        .alertError("Couldn't Save Deck", item: $createError) { _ in
            Button("OK", role: .cancel) { createError = nil }
        }
        // iOS 26 removed .confirmationDialog(item:) — migrated to isPresented:presenting:.
        .confirmationDialog(
            "Delete Deck",
            isPresented: Binding(get: { deckToDelete != nil }, set: { if !$0 { deckToDelete = nil } }),
            titleVisibility: .visible,
            presenting: deckToDelete
        ) { deck in
            Button("Delete", role: .destructive) {
                modelContext.delete(deck)
                do { try modelContext.save() } catch { createError = IdentifiableError(message: error.localizedDescription) }
                deckToDelete = nil
            }
            Button("Cancel", role: .cancel) { deckToDelete = nil }
        } message: { deck in
            Text("This will permanently delete \"\(deck.title)\" and all its flashcards.")
        }
        // Observe the full array (not just .count) so that property changes on
        // existing decks — such as a title rename or card-count update — also
        // trigger a re-sort. Observing .count alone misses mutations that don't
        // change the number of decks but do affect sort order or display data.
        .onChange(of: studyClass.decks, initial: true) { _, _ in
            sortedDecks = studyClass.decks.sorted { $0.createdAt < $1.createdAt }
        }
    }

    private var deckList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(sortedDecks) { deck in
                    NavigationLink(value: deck) {
                        DeckRowCard(deck: deck)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            deckToDelete = deck
                        } label: {
                            Label("Delete Deck", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.stack.fill")
                .font(.system(size: 48))
                .foregroundStyle(AppColor.brand.opacity(0.4))
            Text("No decks yet")
                .font(.title3.weight(.semibold))
            Text("Add a deck, then scan your notes to build flashcards.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxHeight: .infinity)
    }

    private var addButton: some View {
        Button {
            showAddDeck = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.callout.weight(.bold))
                Text("New Deck")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 28)
            .frame(height: 52)
            .background(AppColor.brand, in: Capsule())
            .foregroundStyle(AppColor.onBrand)
            .shadow(color: AppColor.brand.opacity(0.4), radius: 12, y: 4)
        }
        .padding(.bottom, 32)
    }

    private var addDeckSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Deck title (e.g. Chapter 4)", text: $newDeckTitle)
                }
            }
            .navigationTitle("New Deck")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAddDeck = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        createDeck()
                    }
                    .disabled(newDeckTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func createDeck() {
        let deck = Deck(title: newDeckTitle.trimmingCharacters(in: .whitespaces))
        // Setting deck.studyClass automatically updates studyClass.decks via SwiftData's
        // inverse relationship — the explicit append is redundant and causes a second
        // dirty-write on studyClass for the same relationship mutation.
        deck.studyClass = studyClass
        modelContext.insert(deck)
        do {
            try modelContext.save()
            newDeckTitle = ""
            showAddDeck = false
        } catch {
            createError = IdentifiableError(message: error.localizedDescription)
        }
    }
}

// MARK: - Deck Row Card

private struct DeckRowCard: View {
    let deck: Deck

    var body: some View {
        // Single-pass: flashcardCounts iterates flashcards once for all three values.
        // Calling pendingCount + activeCount + flashcards.count separately costs O(3n).
        let counts = deck.flashcardCounts
        let pending = counts.pending
        let active  = counts.active
        let total   = counts.total
        let progress = total > 0 ? Double(active) / Double(total) : 0

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(deck.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if pending > 0 {
                    Text("\(pending) pending")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color("AccentAmber"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color("AccentAmber").opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 6) {
                ProgressView(value: progress)
                    .tint(AppColor.brand)
                    .accessibilityLabel("\(active) of \(total) cards active")
                Text("\(active)/\(total)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color("CardBG"), in: RoundedRectangle(cornerRadius: 16))
    }
}
