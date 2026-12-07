import Foundation
import Testing
@testable import QuizzerAI

@Suite("Localization Catalog — Core 6 Languages")
struct LocalizationCatalogTests {
    private let coreLanguages = ["en", "tr", "es", "de", "fr", "pt"]

    @Test("App bundle ships all 6 core language localizations")
    func bundleIncludesAllSixLanguages() {
        let localizations = Set(Bundle.main.localizations)
        for lang in coreLanguages {
            #expect(localizations.contains(lang), "Missing .lproj for language '\(lang)' in app bundle")
        }
    }

    @Test("Key UI strings resolve to non-empty localized values in all 6 languages")
    func keyStringsResolveAcrossAllLanguages() throws {
        let sampleKeys = [
            "Scan",
            "Decks",
            "Profile",
            "New Deck",
            "Accent",
            "Edit Card",
            "Save Changes",
            "Start free — 5 page scans, no subscription",
            "Daily Study Reminder · 20:00",
            "Meet Nori. Point your camera at any note or textbook — get up to 5 flashcards offline in seconds."
        ]

        for lang in coreLanguages {
            let lprojPath = try #require(
                Bundle.main.path(forResource: lang, ofType: "lproj"),
                "Missing \(lang).lproj in main bundle"
            )
            let langBundle = try #require(Bundle(path: lprojPath))

            for key in sampleKeys {
                let sentinel = "__MISSING_LOCALIZATION__"
                let resolved = langBundle.localizedString(forKey: key, value: sentinel, table: nil)
                #expect(resolved != sentinel, "Key '\(key)' missing in \(lang)")
                #expect(!resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @Test("Turkish and Spanish translations differ from English for core UI copy")
    func nonEnglishTranslationsAreTranslated() throws {
        let trPath = try #require(Bundle.main.path(forResource: "tr", ofType: "lproj"))
        let esPath = try #require(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let trBundle = try #require(Bundle(path: trPath))
        let esBundle = try #require(Bundle(path: esPath))

        #expect(trBundle.localizedString(forKey: "Decks", value: nil, table: nil) == "Desteler")
        #expect(trBundle.localizedString(forKey: "Accent", value: nil, table: nil) == "Vurgu Rengi")
        #expect(trBundle.localizedString(forKey: "Edit Card", value: nil, table: nil) == "Kartı Düzenle")
        #expect(esBundle.localizedString(forKey: "Edit Card", value: nil, table: nil) == "Editar tarjeta")
    }
}
