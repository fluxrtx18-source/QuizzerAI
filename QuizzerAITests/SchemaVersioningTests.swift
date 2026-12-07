import Testing
import Foundation
import SwiftData
@testable import QuizzerAI

// MARK: - SchemaVersioning Tests
//
// Validates the structural contracts of `QuizzerAIMigrationPlan` that SwiftData
// silently depends on at runtime:
//
//   • Schema count   — SwiftData needs every intermediate version in the `schemas` array
//                      to construct the migration path. A missing version causes a silent
//                      store-deletion fallback and unrecoverable data loss.
//   • Stage count    — one `.lightweight` stage per hop (V1→V2, V2→V3, V3→V4).
//                      An absent stage means the hop is skipped; an extra stage is a
//                      compile/runtime assertion failure.
//   • Version order  — `schemas` must be sorted ascending; SwiftData walks the array
//                      left-to-right to resolve the upgrade path.
//   • Model coverage — each schema must expose all persistent models so the entity
//                      fingerprint is computed correctly for lightweight comparisons.
//
// ⚠️  These are white-box structural tests, NOT migration-path integration tests.
//     If a custom (non-lightweight) stage is ever added, add an integration test that
//     spins up an in-memory ModelContainer at the old schema, inserts records, runs the
//     migration, and asserts data integrity (see the warning comment in SchemaVersioning.swift).

@Suite("QuizzerAIMigrationPlan")
struct SchemaVersioningTests {

    // MARK: - Schema count

    @Test("migration plan contains exactly 4 versioned schemas")
    func schemaCount() {
        #expect(QuizzerAIMigrationPlan.schemas.count == 4,
                "Adding or removing a schema version requires updating this test. Skipping an intermediate version causes SwiftData to delete the store.")
    }

    // MARK: - Stage count

    @Test("migration plan contains exactly 3 lightweight migration stages")
    func stageCount() {
        // V1→V2 (tags), V2→V3 (SR fields), V3→V4 (indexes)
        #expect(QuizzerAIMigrationPlan.stages.count == 3,
                "Stage count must equal (schema count − 1). A missing stage causes the corresponding schema hop to be skipped.")
    }

    // MARK: - Version identifiers

    @Test("schemas contain version identifiers V1.0.0 through V4.0.0")
    func versionIdentifiers() {
        let versions = QuizzerAIMigrationPlan.schemas.map { $0.versionIdentifier }
        #expect(versions.contains(Schema.Version(1, 0, 0)))
        #expect(versions.contains(Schema.Version(2, 0, 0)))
        #expect(versions.contains(Schema.Version(3, 0, 0)))
        #expect(versions.contains(Schema.Version(4, 0, 0)))
    }

    @Test("all schema version identifiers are unique (no duplicate versions)")
    func uniqueVersionIdentifiers() {
        let versions = QuizzerAIMigrationPlan.schemas.map { $0.versionIdentifier }
        // Use string representation for Set membership — avoids assuming Hashable conformance
        let uniqueStrings = Set(versions.map { "\($0)" })
        #expect(uniqueStrings.count == versions.count,
                "Duplicate version identifier detected — SwiftData cannot resolve a migration path when the same version appears twice in the schemas array.")
    }

    // MARK: - Ordering

    @Test("schemas array is sorted in ascending version order")
    func schemasAreAscending() {
        let versions = QuizzerAIMigrationPlan.schemas.map { $0.versionIdentifier }
        // Schema.Version conforms to Comparable — sort and compare in-place
        let sorted = versions.sorted()
        #expect(versions == sorted,
                "QuizzerAIMigrationPlan.schemas must be ordered oldest-to-newest. Out-of-order versions cause SwiftData to fail constructing the upgrade path.")
    }

    // MARK: - Model coverage

    @Test("each schema exposes exactly 3 persistent model types")
    func modelCountPerSchema() {
        // StudyClass, Deck, Flashcard — all three must appear in every schema so
        // SwiftData can compute the full entity fingerprint for lightweight comparisons.
        for schema in QuizzerAIMigrationPlan.schemas {
            #expect(schema.models.count == 3,
                    "Schema \(schema.versionIdentifier) must expose 3 models (StudyClass, Deck, Flashcard). A missing model would corrupt the lightweight migration fingerprint.")
        }
    }

    // MARK: - V1→V4 migration default values (T4)
    //
    // ⚠️  A true migration integration test requires a file-based ModelContainer
    //     seeded at an old schema, which is impractical in unit tests (SwiftData
    //     in-memory stores always use the current schema; migrations only run on
    //     file-based stores). This suite tests the MODEL-LEVEL DEFAULTS instead —
    //     the values SwiftData writes into the new columns during a lightweight
    //     migration are exactly the Swift default values on the model properties.
    //     If a default is wrong here, it is wrong in production migrations too.
    //
    // V2→V3 adds three SR fields (easeFactor, intervalDays, nextReviewDate).
    // A V1/V2 card migrated to V4 inherits these defaults:
    //   easeFactor   = 2.5  (SM-2 baseline; wrong default breaks interval ramp)
    //   intervalDays = 0    (new card, no prior intervals)
    //   nextReviewDate = nil (nil = never scheduled = always due)
    //
    // If easeFactor defaulted to 0 instead of 2.5 after migration, the second
    // successful review would compute interval = max(1, 1 × 0) = 1 day instead
    // of the correct 6 days, silently breaking the SM-2 graduation ramp forever.

    @Suite("V1→V4 migration model defaults")
    struct MigrationDefaultTests {

        @Test("easeFactor defaults to 2.5 (SM-2 baseline — critical for correct interval ramp)")
        func easeFactorDefaultsToSM2Baseline() {
            let card = Flashcard()
            #expect(card.easeFactor == 2.5,
                    "easeFactor must default to 2.5 (SM-2 spec baseline). A zero default would collapse the second-review interval from 6 days to 1.")
        }

        @Test("intervalDays defaults to 0 (new-card state, no prior interval)")
        func intervalDaysDefaultsToZero() {
            let card = Flashcard()
            #expect(card.intervalDays == 0,
                    "intervalDays must default to 0 so a migrated card enters the first-review tier.")
        }

        @Test("nextReviewDate defaults to nil (never scheduled = immediately due)")
        func nextReviewDateDefaultsToNil() {
            let card = Flashcard()
            #expect(card.nextReviewDate == nil,
                    "nextReviewDate must default to nil — nil means 'never scheduled' which Flashcard.isDue interprets as 'due now'.")
        }

        @Test("Migrated card is immediately due for review (isDue == true on first cold launch)")
        func migratedCardIsImmediatelyDue() {
            let card = Flashcard()
            card.state = .active   // simulate post-migration active state
            // isDue: state == .active && (nextReviewDate == nil || Date.now >= nextReviewDate)
            // → state is active ✓, nextReviewDate is nil → isDue = true
            #expect(card.isDue == true,
                    "A freshly-migrated active card (nextReviewDate == nil) must be due immediately.")
        }
    }
}
