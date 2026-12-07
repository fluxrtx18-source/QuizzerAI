import SwiftData
import Foundation

// MARK: - Schema V1 (initial release)
//
// The `models` array lists the RUNTIME @Model types — NOT nested frozen
// snapshots. Having multiple @Model classes that share the same entity name
// (e.g. a nested SchemaV1.StudyClass and the top-level StudyClass) causes
// SwiftData to register duplicate entity names and fail with a fatal cast
// error when fetching. Only the runtime types should carry the @Model macro.
//
// For lightweight migrations (additive changes), SwiftData reads the stored
// Core Data schema metadata to determine what the store looked like at V1.
// It compares that stored schema against the current model shape and applies
// the necessary column additions automatically — no frozen snapshot required.
//
// ⚠️  If a future version requires a *custom* (non-lightweight) migration,
// add a SchemaV3 here with runtime types, write a custom MigrationStage, and
// update QuizzerAIMigrationPlan. Do NOT add nested @Model snapshots.

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    /// Points at the runtime model types. SwiftData uses the stored schema
    /// metadata (not a frozen snapshot) to diff V1 → V2.
    static var models: [any PersistentModel.Type] {
        [StudyClass.self, Deck.self, Flashcard.self]
    }
}

// MARK: - Schema V2 (adds tags: [String] to Flashcard)

enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [StudyClass.self, Deck.self, Flashcard.self]
    }
}

// MARK: - Schema V3 (adds spaced repetition fields to Flashcard)

enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [StudyClass.self, Deck.self, Flashcard.self]
    }
}

// MARK: - Schema V4 (adds database indexes)
//
// Adds #Index macros to Flashcard (stateRawValue, nextReviewDate, capturedAt),
// Deck (createdAt), and StudyClass (createdAt). Index additions are always a
// lightweight migration — no data is changed, SQLite simply creates the B-tree
// index entries from the existing rows.

enum SchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [StudyClass.self, Deck.self, Flashcard.self]
    }
}

// MARK: - Migration Plan
//
// All V1→V4 changes are purely additive (new columns with defaults, new indexes).
// QuizzerAIMigrationPlan is defined below for documentation and future extension,
// but it is NOT passed to ModelContainer in QuizzerAIApp.swift.
//
// ⚠️  iOS 26 behaviour change: NSLightweightMigrationStage now asserts that the
// fromVersion and toVersion of every stage have DIFFERENT entity checksums.
// All VersionedSchemas here point at the same live runtime types, producing
// identical fingerprints, which previously crashed the app at launch with
// "Duplicate version checksums detected". SwiftData's inferred lightweight
// migration (no plan) handles additive-only schemas correctly and avoids this.
//
// Re-introduce migrationPlan: QuizzerAIMigrationPlan.self in QuizzerAIApp ONLY
// if a future version requires a custom stage — at that point EVERY VersionedSchema
// involved in the custom stage MUST use frozen nested @Model snapshots, not live
// runtime types, so each schema version produces a distinct checksum.
//
// ⚠️  DANGER — Adding a V5 custom stage (rename, type change, data transform):
//
//   1. You MUST introduce frozen snapshot types for EVERY version involved in the
//      custom stage (SchemaV_old AND SchemaV_new). Do NOT point a custom stage at
//      the live runtime types — identical checksums will crash ModelContainer.init().
//
//   2. The `schemas` array MUST list every intermediate version. Skipping a version
//      identifier (e.g. going V1 → V5 with nothing in between) makes SwiftData
//      unable to construct the migration path and falls back to deleting the store.
//
//   3. Unit-test assertion: when you add a custom stage, add a corresponding test
//      in QuizzerAITests that creates a ModelContainer with an in-memory store at
//      the *old* schema version, inserts known records, runs the migration, and
//      asserts the records are present and correctly transformed in the *new* schema.
//      Without this test, silent data loss during migration is undetectable until
//      a user files a bug report. See Apple's MigrationTests template for the pattern.
//
//   4. App Store distribution: custom migrations run on the main thread during
//      ModelContainer.init(). Keep them fast (<200 ms). Offload heavy data transforms
//      to a BGProcessingTask and show an "upgrading" spinner in the UI if needed.

enum QuizzerAIMigrationPlan: SchemaMigrationPlan {

    /// Ordered list of all schema versions. SwiftData walks this list to determine
    /// the migration path from the stored version to the current (last) version.
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
    }

    /// One lightweight stage per hop. No custom stages — all changes are additive.
    ///
    /// Stage ordering: V1 → V2 (adds tags) → V3 (adds SM-2 fields) → V4 (adds indexes).
    /// A user upgrading from V1 directly to V4 will have all three stages applied in
    /// sequence, ensuring column additions happen in the correct dependency order.
    static var stages: [MigrationStage] {
        [
            // V1 → V2: adds `tags: [String] = []` to Flashcard
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            // V2 → V3: adds `easeFactor`, `intervalDays`, `nextReviewDate` to Flashcard
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            // V3 → V4: adds #Index on Flashcard(stateRawValue, nextReviewDate, capturedAt),
            //           Deck(createdAt), StudyClass(createdAt)
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}
