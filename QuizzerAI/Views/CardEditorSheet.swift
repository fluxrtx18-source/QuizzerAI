import SwiftUI
import SwiftData
import os

/// Edit an existing flashcard or create a manual one.
///
/// - `.edit`: updates question / answer / explanation / difficulty / deck in place.
///   SM-2 history (`easeFactor`, `intervalDays`, `nextReviewDate`) is preserved unless
///   the user explicitly taps "Reset Study Progress".
/// - `.create`: inserts a brand-new `.active` card. Manual cards are free — they never
///   consume the 5-scan free quota.
struct CardEditorSheet: View {

    enum Mode {
        case edit(Flashcard)
        case create(Deck)
    }

    let mode: Mode

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Deck.createdAt) private var allDecks: [Deck]

    @State private var question = ""
    @State private var answer = ""
    @State private var explanation = ""
    @State private var difficulty = 3
    @State private var selectedDeck: Deck?
    @State private var showDeleteConfirm = false
    @State private var saveError: IdentifiableError?
    @State private var didLoad = false

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var canSave: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Question") {
                    TextField("Question", text: $question, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section("Answer") {
                    TextField("Answer", text: $answer, axis: .vertical)
                        .lineLimit(2...8)
                }
                Section("Memory hook (optional)") {
                    TextField("Explanation or memory hook", text: $explanation, axis: .vertical)
                        .lineLimit(1...4)
                }
                Section("Difficulty") {
                    Picker("Difficulty", selection: $difficulty) {
                        ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if allDecks.count > 1 {
                    Section("Deck") {
                        Picker("Deck", selection: $selectedDeck) {
                            ForEach(allDecks) { deck in
                                Text(deck.title).tag(Optional(deck))
                            }
                        }
                    }
                }
                if case .edit(let card) = mode {
                    Section {
                        Button("Reset Study Progress") { resetProgress(card) }
                        Button("Delete Card", role: .destructive) { showDeleteConfirm = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color("BG").ignoresSafeArea())
            .navigationTitle(isEditing ? "Edit Flashcard" : "New Flashcard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete Flashcard", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteCard() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete this flashcard.")
            }
            .alertError("Couldn't Save Card", item: $saveError) { _ in
                Button("OK", role: .cancel) { saveError = nil }
            }
            .onAppear(perform: loadIfNeeded)
        }
        .presentationDetents([.large])
    }

    // MARK: - Logic

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        switch mode {
        case .edit(let card):
            question = card.question ?? ""
            answer = card.answer ?? ""
            explanation = card.explanation ?? ""
            difficulty = card.difficulty ?? 3
            selectedDeck = card.deck
        case .create(let deck):
            selectedDeck = deck
        }
    }

    private func save() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !a.isEmpty else { return }

        switch mode {
        case .edit(let card):
            card.question = q
            card.answer = a
            card.explanation = e.isEmpty ? nil : e
            card.difficulty = difficulty
            if let deck = selectedDeck, deck !== card.deck { card.deck = deck }
        case .create(let deck):
            let card = Flashcard()
            card.question = q
            card.answer = a
            card.explanation = e.isEmpty ? nil : e
            card.difficulty = difficulty
            card.state = .active
            card.deck = selectedDeck ?? deck
            modelContext.insert(card)
        }

        do {
            try modelContext.save()
            dismiss()
        } catch {
            AppLog.ui.warning("CardEditor save failed: \(error.localizedDescription, privacy: .public)")
            modelContext.rollback()
            saveError = IdentifiableError(message: error.localizedDescription)
        }
    }

    private func resetProgress(_ card: Flashcard) {
        card.easeFactor = 2.5
        card.intervalDays = 0
        card.nextReviewDate = nil
        card.reviewCount = 0
        card.correctCount = 0
        card.lastReviewedAt = nil
        do { try modelContext.save() } catch {
            saveError = IdentifiableError(message: error.localizedDescription)
        }
    }

    private func deleteCard() {
        guard case .edit(let card) = mode else { return }
        modelContext.delete(card)
        do {
            try modelContext.save()
            dismiss()
        } catch {
            saveError = IdentifiableError(message: error.localizedDescription)
        }
    }
}
