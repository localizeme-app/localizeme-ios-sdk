import Foundation
import Testing
@testable import LocalizeMe

@Suite struct LanguageResolverTests {
    func resolve(_ preferred: [String], _ available: [String: [String]], override: String? = nil) -> String? {
        LanguageResolver.resolve(preferred: preferred, available: available, override: override)
    }

    @Test func exactMatchWinsOverBase() {
        #expect(resolve(["pt-BR"], ["pt": [], "pt-BR": []]) == "pt-BR")
    }

    @Test func fallsBackToBaseLanguage() {
        #expect(resolve(["pt-BR", "en"], ["pt": [], "en": []]) == "pt")
    }

    @Test func nextPreferredLanguageWhenFirstIsUnpublished() {
        #expect(resolve(["fi", "de-DE"], ["en": [], "de": []]) == "de")
    }

    @Test func underscoresAndCaseDoNotMatter() {
        #expect(resolve(["ZH_hant"], ["zh-Hant": []]) == "zh-Hant")
        #expect(resolve(["pt_BR"], ["pt-br": []]) == "pt-br")
    }

    @Test func overrideWins() {
        #expect(resolve(["en"], ["en": [], "lt": []], override: "lt") == "lt")
    }

    @Test func unpublishedOverrideFallsBackToTheDevice() {
        #expect(resolve(["de"], ["de": [], "en": []], override: "fi") == "de")
    }

    @Test func nothingMatches() {
        // Apple's matcher answers "en" here; that is its fallback, not a match.
        #expect(resolve(["fi"], ["en": []]) == nil)
        #expect(resolve(["fi"], ["en": [], "de": []]) == nil)
        #expect(resolve([], ["en": []]) == nil)
        #expect(resolve(["en"], [:]) == nil)
    }

    @Test func alternativeCodesResolveToTheirLanguage() {
        let available = ["no": ["nb", "nb-NO"], "en": []]
        #expect(resolve(["nb-NO", "en"], available) == "no")
        #expect(resolve(["nb", "en"], available) == "no")
        #expect(resolve(["en"], available, override: "nb") == "no")
        // Apple relates nb to no on its own; the codes matter for aliases it
        // does not know, such as a project serving Swiss German speakers German.
        #expect(resolve(["nb-NO", "en"], ["no": [], "en": []]) == "no")
        #expect(resolve(["gsw-CH", "en"], ["de": ["gsw"], "en": []]) == "de")
        #expect(resolve(["gsw-CH", "en"], ["de": [], "en": []]) == "en")
    }

    @Test func subtagsAreDroppedOneAtATime() {
        #expect(resolve(["zh-Hant-TW"], ["zh-Hant": [], "zh": []]) == "zh-Hant")
        #expect(resolve(["zh-Hant-TW"], ["zh": []]) == "zh")
        #expect(resolve(["zh-TW"], ["zh-Hans": [], "zh-Hant": []]) == "zh-Hant")
        // Another script of the same language is not a match.
        #expect(resolve(["zh-Hant"], ["zh-Hans": []]) == nil)
    }

    @Test func theRenderedLocalizationLeadsTheDeviceList() {
        // A Swiss device prefers German, but the binary only renders French.
        #expect(resolve(["fr", "de-CH", "fr-CH"], ["de": [], "fr": []]) == "fr")
        #expect(resolve(["de-CH", "fr-CH"], ["de": [], "fr": []]) == "de")
    }
}

@Suite struct FormatSpecifiersTests {
    @Test func readsPositionsAndKinds() {
        #expect(FormatSpecifiers.signature("Hallo %lld") == [1: "i"])
        #expect(FormatSpecifiers.signature("%@ has %d items (%.1f%%)") == [1: "@", 2: "i", 3: "f"])
        #expect(FormatSpecifiers.signature("%2$@ %1$@") == [1: "@", 2: "@"])
        #expect(FormatSpecifiers.signature("%*d") == [1: "i", 2: "i"])
        #expect(FormatSpecifiers.signature("%.*f") == [1: "i", 2: "f"])
        #expect(FormatSpecifiers.signature("%1$*2$d") == [1: "i", 2: "i"])
        #expect(FormatSpecifiers.signature("%#@count@ left") == [1: "#@"])
        #expect(FormatSpecifiers.signature("%'d %-5s %+.3e %#x %zu %C %S %p") == [
            1: "i", 2: "s", 3: "f", 4: "i", 5: "i", 6: "c", 7: "s", 8: "p",
        ])
        #expect(FormatSpecifiers.signature("plain") == [:])
        #expect(FormatSpecifiers.signature("100%%") == [:])
        #expect(FormatSpecifiers.signature("") == [:])
    }

    @Test func refusesWhatItCannotRead() {
        #expect(FormatSpecifiers.signature("%n") == nil)
        #expect(FormatSpecifiers.signature("%y") == nil)
        // A % that ends the string is text, not a placeholder.
        #expect(FormatSpecifiers.signature("100%") == [:])
        #expect(FormatSpecifiers.signature("%#@count") == nil)
        // One slot, two kinds.
        #expect(FormatSpecifiers.signature("%1$d %1$@") == nil)
    }

    @Test func compatibility() {
        // Reordering positional arguments is fine.
        #expect(FormatSpecifiers.compatible("%2$@ hat %1$d", "%d items for %@"))
        // Reordering unpositioned ones is not.
        #expect(!FormatSpecifiers.compatible("%@ hat %d", "%d items for %@"))
        // Length modifiers do not matter.
        #expect(FormatSpecifiers.compatible("%ld Dinge", "%d things"))
        #expect(!FormatSpecifiers.compatible("%@", "bad %lld"))
        #expect(!FormatSpecifiers.compatible("Hallo", "Hallo %@"))
        // A % that ends the string is text on both sides.
        #expect(FormatSpecifiers.compatible("Sparen Sie 20%", "Save 20%"))
        #expect(!FormatSpecifiers.compatible("%d%", "Save 20%"))
        #expect(!FormatSpecifiers.compatible("Hallo %@", "Hallo"))
        #expect(!FormatSpecifiers.compatible("%n", "%n"))
        #expect(FormatSpecifiers.compatible("Startseite", "Home"))
    }

    @Test func aPercentSignInUnformattedTextIsText() {
        func usable(_ ota: String, for shipped: String, key: String = "key") -> Bool {
            FormatSpecifiers.compatibleUnformatted(ota, shipped, key: key)
        }
        #expect(usable("50% Rabatt", for: "50% off"))
        #expect(usable("50 % de réduction", for: "50% off"))
        #expect(usable("50\u{A0}% d’économies", for: "50% off"))
        #expect(usable("%50 indirim", for: "50% off"))
        #expect(usable("100%ig sicher", for: "100% safe"))
        #expect(usable("20%-os kedvezmény", for: "Discount"))
        #expect(usable("Ganze 20%.", for: "Save 20%!"))
        #expect(usable("20%, 30% oder 50%", for: "(20%) 30% (50%)"))
        #expect(usable("50% nuolaida", for: "50% off"))
        // A key that is the English text.
        #expect(usable("50% Rabatt", for: "50% off", key: "50% off"))
        // Links.
        #expect(usable("https://a.b/c%20d%C3%A8", for: "https://a.b/a%20b"))
        // About to be formatted, each of these would be read as a specifier.
        #expect(!FormatSpecifiers.compatible("50% Rabatt", "50% off"))
        #expect(!FormatSpecifiers.compatible("20%-os kedvezmény", "Discount"))
    }

    @Test func unformattedTextIsStillComparedByItsPlaceholders() {
        func usable(_ ota: String, for shipped: String, key: String = "key") -> Bool {
            FormatSpecifiers.compatibleUnformatted(ota, shipped, key: key)
        }
        #expect(usable("%2$@ hat %1$d", for: "%d items for %@"))
        #expect(!usable("Hallo %d", for: "Hi %@"))
        #expect(!usable("Hallo", for: "Hi %@"))
        #expect(!usable("Hallo %@", for: "Hi"))
        #expect(!usable("50% Rabatt für %@", for: "50% off"))
        #expect(!usable("%n", for: "Hi"))
        #expect(!usable("%1$y", for: "Hi"))
        #expect(!usable("%*y", for: "Hi"))
        // Real widths and flags are placeholders, not links or hyphens.
        #expect(!usable("Summe %10@", for: "Total %10d"))
        #expect(!usable("Summe %-5@", for: "Total %-5d"))
        #expect(!usable("S%d", for: "S%dE%d"))
        #expect(!usable("%@", for: "%ig"))
        // A template keeps every % it needs escaped.
        #expect(usable("%d %% Rabatt", for: "%d%% off"))
        #expect(!usable("%d% Rabatt", for: "%d%% off"))
        #expect(!usable("50% sparen", for: "50%% off"))
        // So does the text of a key that SwiftUI formats.
        #expect(!usable("20% sparen", for: "Items", key: "items %lld"))
        #expect(!usable("20% sparen", for: "Items", key: "items 100%%"))
        #expect(usable("Artikel", for: "Items", key: "items %lld"))
    }

    @Test func identifierLikeKeys() {
        #expect(FormatSpecifiers.looksLikeIdentifier("home.title"))
        #expect(FormatSpecifiers.looksLikeIdentifier("Settings_Title-2"))
        #expect(FormatSpecifiers.looksLikeIdentifier(String(repeating: "a", count: 128)))
        #expect(!FormatSpecifiers.looksLikeIdentifier(String(repeating: "a", count: 129)))
        #expect(!FormatSpecifiers.looksLikeIdentifier(""))
        #expect(!FormatSpecifiers.looksLikeIdentifier("Hello, world!"))
        #expect(!FormatSpecifiers.looksLikeIdentifier("greeting %lld"))
        #expect(!FormatSpecifiers.looksLikeIdentifier("Straße"))
    }
}

@Suite final class StoreTests {
    let store: Store

    init() {
        store = Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    deinit {
        store.wipe()
    }

    @Test func snapshotRoundTrip() throws {
        #expect(store.loadSnapshot(named: "current") == nil)
        let snapshot = Snapshot(version: 7, sourceLanguage: "en", bundles: ["de": "abc"], codes: ["de": ["de-DE"]])
        try store.saveSnapshot(snapshot, named: "current")
        #expect(store.loadSnapshot(named: "current") == snapshot)
        // Overwriting goes through the replace path.
        try store.saveSnapshot(Snapshot(version: 8, sourceLanguage: nil, bundles: [:], codes: [:]), named: "current")
        #expect(store.loadSnapshot(named: "current")?.version == 8)
        store.removeSnapshot(named: "current")
        #expect(store.loadSnapshot(named: "current") == nil)
    }

    @Test func manifestRoundTrip() throws {
        #expect(store.loadManifest() == nil)
        let json = """
        {"version": 3, "platform": "ios", "source_language": "en", "languages": {
          "no": {"url": "https://api.test/b/no.json", "sha256": "abc", "size": 10, "strings": 1, "codes": ["nb", "nb-NO"]},
          "en": {"url": "https://api.test/b/en.json", "sha256": "def", "size": 10, "strings": 1}
        }}
        """
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(json.utf8))
        #expect(manifest.languages["no"]?.codes == ["nb", "nb-NO"])
        #expect(manifest.languages["en"]?.codes == nil)
        #expect(manifest.codesByLanguage == ["no": ["nb", "nb-NO"], "en": []])
        try store.saveManifest(manifest)
        #expect(store.loadManifest() == manifest)
    }

    @Test func bundlesArePrunedByHash() throws {
        let body = #"{"v":1,"project":1,"platform":"ios","lang":"de","strings":{"a":"b"}}"#.data(using: .utf8)!
        try store.saveBundle(body, sha256: "keep")
        try store.saveBundle(body, sha256: "drop")
        #expect(store.loadBundle(sha256: "keep")?.strings == ["a": "b"])
        store.pruneBundles(keeping: ["keep"])
        #expect(store.hasBundle(sha256: "keep"))
        #expect(!store.hasBundle(sha256: "drop"))
    }

    @Test func etagRoundTrip() {
        #expect(store.manifestETag == nil)
        store.saveManifestETag("\"abc\"")
        #expect(store.manifestETag == "\"abc\"")
        store.saveManifestETag(nil)
        #expect(store.manifestETag == nil)
    }
}

@Suite struct ReporterTests {
    @Test func errorsAreDeduplicatedByTypePerLaunch() {
        let reporter = Reporter()
        reporter.recordError(LocalizeMeError(kind: .network, message: "one"))
        reporter.recordError(LocalizeMeError(kind: .network, message: "two"))
        reporter.recordError(LocalizeMeError(kind: .storage, message: "three"))
        let errors = reporter.drain().errors
        #expect(errors.map { $0["type"] } == ["network", "storage"])
        #expect(reporter.isEmpty)
    }

    @Test func formatMismatchesAreDeduplicatedPerKey() {
        let reporter = Reporter()
        reporter.recordError(LocalizeMeError(kind: .formatMismatch, message: "a %d"))
        reporter.recordError(LocalizeMeError(kind: .formatMismatch, message: "a %d"))
        reporter.recordError(LocalizeMeError(kind: .formatMismatch, message: "b %@"))
        let errors = reporter.drain().errors
        #expect(errors.map { $0["message"] } == ["a %d", "b %@"])
    }

    @Test func missingKeysAreDeduplicatedAndCapped() {
        let reporter = Reporter()
        reporter.recordMissingKey("a", language: "de")
        reporter.recordMissingKey("a", language: "de")
        reporter.recordMissingKey("a", language: "en")
        for i in 0..<500 { reporter.recordMissingKey("k\(i)", language: nil) }
        let missing = reporter.drain().missingKeys
        #expect(missing.count == Reporter.maxMissingKeysPerLaunch)
        #expect(missing.filter { $0["key"] == "a" }.count == 2)
    }

    @Test func restorePutsFailedReportsBack() {
        let reporter = Reporter()
        reporter.recordError(LocalizeMeError(kind: .network, message: "x"))
        reporter.recordFallbackKey("a", language: "de", value: "A")
        let report = reporter.drain()
        #expect(reporter.isEmpty)
        reporter.restore(report)
        #expect(reporter.drain().fallbackKeys == [["key": "a", "language": "de", "value": "A"]])
    }

    @Test func fallbackKeysAreKeptOncePerLanguageWithTheirTextCapped() {
        let reporter = Reporter()
        reporter.recordFallbackKey("a", language: "de", value: "Erste ")
        reporter.recordFallbackKey("a", language: "de", value: "Zweite")
        reporter.recordFallbackKey("a", language: "en", value: String(repeating: "x", count: 5000))
        for i in 0..<600 { reporter.recordFallbackKey("k\(i)", language: "de", value: "v") }
        let fallback = reporter.drain().fallbackKeys
        #expect(fallback.count == Reporter.maxFallbackKeysPerLaunch)
        // The first text seen stands, untrimmed: it is what the app showed.
        #expect(fallback.first { $0["key"] == "a" && $0["language"] == "de" }?["value"] == "Erste ")
        #expect(fallback.first { $0["language"] == "en" }?["value"]?.count == Reporter.maxFallbackValueLength)

        // Once per launch: sent is sent.
        reporter.recordFallbackKey("a", language: "de", value: "Erste ")
        #expect(reporter.isEmpty)

        reporter.setEnabled(false)
        reporter.recordFallbackKey("b", language: "de", value: "B")
        #expect(reporter.isEmpty)
        // Consent given again starts over.
        reporter.setEnabled(true)
        reporter.recordFallbackKey("a", language: "de", value: "A")
        #expect(!reporter.isEmpty)
    }
}

@Suite struct HashingTests {
    @Test func sha256() {
        #expect(
            Hashing.sha256Hex("abc".data(using: .utf8)!)
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }
}
