import Foundation
import Testing
@testable import LocalizeMe
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(AppKit)
import AppKit
#endif

/// The interception surface. Part of `ClientTests` because the swizzle and the
/// facade are process-wide, so these must not run alongside the other tests.
extension ClientTests {
    @Test func plainLookupsReturnTheOTAValue() async {
        await install(makeClient(intercept: true))
        #expect(NSLocalizedString("greeting %lld", comment: "") == "Hallo %lld")
        #expect(Bundle.main.localizedString(forKey: "greeting %lld", value: nil, table: nil) == "Hallo %lld")
        #expect(String(format: NSLocalizedString("greeting %lld", comment: ""), 7) == "Hallo 7")
        // A default value does not stand in the way of an OTA hit.
        #expect(NSLocalizedString("home.title", value: "Home", comment: "") == "Startseite")
    }

    @Test func attributedLookupsReturnTheOTAValueParsedAsMarkdown() async throws {
        await install(makeClient(intercept: true))
        let plain = AttributedString(Bundle.main.__localizedAttributedString(forKey: "home.title", value: nil, table: nil))
        #expect(String(plain.characters) == "Startseite")
        #expect(plain.runs.first?.languageIdentifier == "de")

        let markdown = AttributedString(Bundle.main.__localizedAttributedString(forKey: "md", value: nil, table: nil))
        #expect(String(markdown.characters) == "Startseite")
        let bold = try #require(markdown.runs.first)
        #expect(String(markdown.characters[bold.range]) == "Start")
        #expect(bold.inlinePresentationIntent == .stronglyEmphasized)
        #expect(markdown.runs.count == 2)
        // The shipped attributed string is still reachable and untouched.
        #expect(Swizzle.shippedAttributedString(bundle: .main, key: "md", value: nil, table: nil).string == "md")
    }

    @Test func aPlaceholderMismatchFallsBackToTheShippedStringOnEveryPath() async {
        let client = makeClient(intercept: true)
        await install(client)
        #expect(NSLocalizedString("bad %lld", comment: "") == "bad %lld")
        #expect(Bundle.main.__localizedAttributedString(forKey: "bad %lld", value: nil, table: nil).string == "bad %lld")
        #expect(LocalizeMe.localizedString(forKey: "bad %lld") == "bad %lld")
        #expect(LocalizeMe.localizedString(forKey: "bad %lld", arguments: 7) == "bad 7")
        #expect(LocalizeMe.string("bad %lld", fallback: "bad %lld") == "bad %lld")
        // The raw value is still there for apps that know what they are doing.
        #expect(LocalizeMe.string("bad %lld") == "%@")
        // Reported once for the key, however often it was asked for.
        let report = client.reporter.drain()
        #expect(report.errors == [["type": "format_mismatch", "message": "bad %lld"]])
        // The live strings have the key: a mismatch is not a key they lack.
        #expect(report.fallbackKeys.isEmpty)
    }

    /// Starts a client whose app ships `shipped` in German and whose release
    /// has `ota`, and returns it with the app's bundle.
    private func installGerman(shipped: [String: String], ota: [String: String]) async throws -> (client: Client, app: Bundle) {
        let app = try makeStringsBundle(shipped)
        server.strings["de"] = ota
        let client = makeClient(languages: ["de"], intercept: true, appBundle: app)
        await install(client)
        #expect(client.language == "de")
        return (client, app)
    }

    @Test func aPercentSignInOrdinaryTextIsNotAPlaceholder() async throws {
        let cases: [(key: String, shipped: String, ota: String)] = [
            ("promo.off", "50% off", "50% Rabatt"),
            ("promo.today", "Save 20% today", "Spare heute 20%"),
            ("promo.save", "Save 20%", "20% sparen"),
            ("promo.new", "Discount", "20% Rabatt"),
            ("promo.hyphen", "20% off", "20%-os kedvezmény"),
        ]
        let (client, app) = try await installGerman(
            shipped: Dictionary(uniqueKeysWithValues: cases.map { ($0.key, $0.shipped) }),
            ota: Dictionary(uniqueKeysWithValues: cases.map { ($0.key, $0.ota) })
        )
        for (key, shipped, ota) in cases {
            #expect(app.localizedString(forKey: key, value: nil, table: nil) == ota)
            #expect(app.__localizedAttributedString(forKey: key, value: nil, table: nil).string == ota)
            #expect(LocalizeMe.localizedString(forKey: key) == ota)
            #expect(LocalizeMe.string(key, fallback: shipped) == ota)
        }
        // A good translation is not an error to report.
        #expect(client.reporter.drain().errors.isEmpty)
    }

    @Test func aTemplateStaysStrictAboutPercentSigns() async throws {
        let cases: [(key: String, shipped: String, ota: String)] = [
            // Formatting these would read an argument that is not there.
            ("off", "%d%% off", "%d% sparen"),
            ("escaped", "50%% off", "50% sparen"),
            ("type", "Hi %@", "Hallo %d"),
            ("added", "Hi", "Hallo %@"),
            // SwiftUI formats what a key with an argument in it looks up,
            // whether or not the shipped text shows the argument.
            ("items %lld", "Items", "20% sparen"),
        ]
        let (client, app) = try await installGerman(
            shipped: Dictionary(uniqueKeysWithValues: cases.map { ($0.key, $0.shipped) }),
            ota: Dictionary(uniqueKeysWithValues: cases.map { ($0.key, $0.ota) })
        )
        for (key, shipped, _) in cases {
            #expect(app.localizedString(forKey: key, value: nil, table: nil) == shipped)
            #expect(app.__localizedAttributedString(forKey: key, value: nil, table: nil).string == shipped)
            #expect(LocalizeMe.localizedString(forKey: key) == shipped)
            #expect(LocalizeMe.string(key, fallback: shipped) == shipped)
        }
        #expect(client.reporter.drain().errors.count == cases.count)
    }

    @Test func textFormattedByTheHelperIsCheckedAsATemplate() async throws {
        // The shipped translation dropped the argument the app still passes.
        let (_, app) = try await installGerman(shipped: ["hi": "Hallo"], ota: ["hi": "20% sparen"])
        #expect(LocalizeMe.localizedString(forKey: "hi", arguments: 7) == "Hallo")
        #expect(LocalizeMe.string("hi", fallback: "Hallo", formatted: true) == "Hallo")
        #expect(LocalizeMe.string("hi", fallback: "Hallo", formatted: false) == "20% sparen")
        // Both verdicts are kept apart, whichever was asked for first.
        #expect(app.localizedString(forKey: "hi", value: nil, table: nil) == "20% sparen")
        #expect(LocalizeMe.localizedString(forKey: "hi", arguments: 7) == "Hallo")
    }

    @Test func aDefaultValueInCodeIsTheShippedString() async throws {
        let (client, app) = try await installGerman(
            shipped: ["listed": "Hi %@"],
            ota: ["same": "Hallo %@", "type": "Hallo %d", "dropped": "Hallo", "plain": "Hallo", "listed": "Hallo %@"]
        )
        func lookup(_ key: String, _ value: String?) -> String {
            app.localizedString(forKey: key, value: value, table: nil)
        }
        #expect(lookup("same", "Hi %@") == "Hallo %@")
        #expect(app.__localizedAttributedString(forKey: "same", value: "Hi %@", table: nil).string == "Hallo %@")
        #expect(lookup("plain", "Hi") == "Hallo")
        #expect(client.reporter.drain().errors.isEmpty)
        // It is checked like any shipped string.
        #expect(lookup("type", "Hi %@") == "Hi %@")
        #expect(lookup("dropped", "Hi %@") == "Hi %@")
        // Each default is judged on its own, not by the first one seen.
        #expect(lookup("same", "Hi") == "Hi")
        #expect(lookup("same", "Hi %@") == "Hallo %@")
        // A string in the app's tables wins over the default, as in Foundation.
        #expect(lookup("listed", "Hi") == "Hallo %@")
        // No default and no entry: only text without placeholders is safe.
        #expect(lookup("same", nil) == "same")
        #expect(lookup("same", "") == "same")
        #expect(lookup("plain", nil) == "Hallo")
    }

    @Test func theHelpersAnswerWhereTheSwizzleCannotReach() async {
        await install(makeClient(intercept: true))
        #expect(LocalizeMe.localizedString(forKey: "home.title") == "Startseite")
        #expect(LocalizeMe.localizedString(forKey: "nobody.has.this") == "nobody.has.this")
        #expect(LocalizeMe.localizedString(forKey: "greeting %lld", arguments: 7) == "Hallo 7")
        #if canImport(SwiftUI)
        #expect(LocalizeMe.text("home.title") == Text(verbatim: "Startseite"))
        // Verbatim: no Markdown.
        #expect(LocalizeMe.text("md") == Text(verbatim: "**Start**seite"))
        #endif
    }

    @Test func interceptionOffLeavesBundleAloneButNotTheHelpers() async {
        await install(makeClient(intercept: false))
        #expect(NSLocalizedString("home.title", comment: "") == "home.title")
        #expect(Bundle.main.__localizedAttributedString(forKey: "home.title", value: nil, table: nil).string == "home.title")
        #expect(LocalizeMe.localizedString(forKey: "home.title") == "Startseite")
        #expect(LocalizeMe.string("home.title") == "Startseite")
    }

    @Test func missingKeysAreReportedOnlyWhenTheyLookLikeKeys() async {
        let client = makeClient(intercept: true, reportMissingKeys: true)
        await install(client)
        #expect(NSLocalizedString("nobody.has.this", comment: "") == "nobody.has.this")
        #expect(Bundle.main.__localizedAttributedString(forKey: "also.missing", value: nil, table: nil).string == "also.missing")
        // A sentence is a view's own text, not a key.
        #expect(NSLocalizedString("Hello, world!", comment: "") == "Hello, world!")
        // A default value means the key is not missing.
        #expect(NSLocalizedString("settings.title", value: "Settings", comment: "") == "Settings")
        // Other bundles are not the app's strings.
        #expect(Bundle(for: ClientTests.self).localizedString(forKey: "other.bundle", value: nil, table: nil) == "other.bundle")
        let missing = client.reporter.drain().missingKeys
        #expect(missing.compactMap { $0["key"] }.sorted() == ["also.missing", "nobody.has.this"])
        #expect(missing.allSatisfy { $0["language"] == "de" })
    }

    /// An app bundle whose German strings are `strings`.
    func makeStringsBundle(_ strings: [String: String]) throws -> Bundle {
        let lproj = root.appendingPathComponent("apps/\(UUID().uuidString).bundle/de.lproj")
        try FileManager.default.createDirectory(at: lproj, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: strings, format: .xml, options: 0)
        try data.write(to: lproj.appendingPathComponent("Localizable.strings"))
        return try #require(Bundle(path: lproj.deletingLastPathComponent().path))
    }

    @Test func keysTheReleaseLacksAreReportedWithTheAppsOwnText() async throws {
        let app = try makeStringsBundle([
            "home.title": "Start (shipped)",
            "redelivery.error": "Zustellung fehlgeschlagen: %@",
            "Welcome back": "Willkommen zurück",
        ])
        let client = makeClient(languages: ["de"], intercept: true, reportMissingKeys: true, appBundle: app)
        await install(client)
        #expect(client.language == "de")

        // The release has this one: nothing to report.
        #expect(app.localizedString(forKey: "home.title", value: nil, table: nil) == "Startseite")
        // It lacks these, so the app shows its own text.
        #expect(app.localizedString(forKey: "redelivery.error", value: nil, table: nil) == "Zustellung fehlgeschlagen: %@")
        #expect(app.__localizedAttributedString(forKey: "Welcome back", value: nil, table: nil).string == "Willkommen zurück")
        // A default value in code is the app's own text too.
        #expect(app.localizedString(forKey: "settings.title", value: "Einstellungen", table: nil) == "Einstellungen")
        // The helpers, for the lookups the swizzle does not reach.
        #expect(LocalizeMe.localizedString(forKey: "redelivery.error") == "Zustellung fehlgeschlagen: %@")
        #expect(LocalizeMe.string("cart.empty", fallback: "Der Warenkorb ist leer") == "Der Warenkorb ist leer")
        // Nobody has this one: a missing key, not a fallback.
        #expect(app.localizedString(forKey: "nobody.has.this", value: nil, table: nil) == "nobody.has.this")

        // Sent with the next check.
        _ = await check(client)
        await settle()
        let sent = server.reports.compactMap { $0["fallback_keys"] as? [[String: String]] }.flatMap { $0 }
        let reported = Dictionary(uniqueKeysWithValues: sent.map { ($0["key"]!, $0["value"]!) })
        #expect(reported == [
            "redelivery.error": "Zustellung fehlgeschlagen: %@",
            "Welcome back": "Willkommen zurück",
            "settings.title": "Einstellungen",
            "cart.empty": "Der Warenkorb ist leer",
        ])
        #expect(sent.allSatisfy { $0["language"] == "de" })
        let missing = server.reports.compactMap { $0["missing_keys"] as? [[String: String]] }.flatMap { $0 }
        #expect(missing.compactMap { $0["key"] } == ["nobody.has.this"])

        // Once per launch: asking again sends nothing new.
        _ = app.localizedString(forKey: "redelivery.error", value: nil, table: nil)
        #expect(client.reporter.drain().fallbackKeys.isEmpty)
    }

    @Test func fallbackKeysAreNotReportedUnlessAskedFor() async throws {
        let app = try makeStringsBundle(["redelivery.error": "Zustellung fehlgeschlagen"])
        let off = makeClient(languages: ["de"], intercept: true, reportMissingKeys: false, appBundle: app)
        await install(off)
        _ = app.localizedString(forKey: "redelivery.error", value: nil, table: nil)
        _ = LocalizeMe.string("cart.empty", fallback: "Leer")
        #expect(off.reporter.isEmpty)

        let stringsOnly = makeClient(languages: ["de"], intercept: true, reportMissingKeys: true, consent: .stringsOnly, appBundle: app)
        await install(stringsOnly)
        _ = app.localizedString(forKey: "redelivery.error", value: nil, table: nil)
        #expect(stringsOnly.reporter.isEmpty)

        // No live language: every key would look left out.
        let finnish = makeClient(languages: ["fi"], intercept: true, reportMissingKeys: true, appBundle: app)
        await install(finnish)
        _ = LocalizeMe.string("cart.empty", fallback: "Leer")
        #expect(finnish.reporter.isEmpty)
    }

    @Test func nothingIsReportedMissingWithoutALiveLanguage() async {
        let client = makeClient(languages: ["fi"], intercept: true, reportMissingKeys: true)
        await install(client)
        #expect(client.language == nil)
        #expect(NSLocalizedString("nobody.has.this", comment: "") == "nobody.has.this")
        #expect(client.reporter.isEmpty)
    }
}

#if canImport(SwiftUI) && os(macOS)
extension ClientTests {
    /// The proof that SwiftUI's own lookups reach the swizzle. AppKit needs a
    /// window server, so this runs only with `LOCALIZEME_UI_TESTS=1 ./test.sh`.
    /// Rendered widths stand in for the text: `Text` never exposes its string.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LOCALIZEME_UI_TESTS"] == "1"))
    @MainActor func swiftUIViewsShowTheOTAValue() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        server.strings["de"]!["deal"] = "20% sparen"
        server.strings["de"]!["deals %lld"] = "20% sparen"
        await install(makeClient(intercept: true))

        func width<V: View>(_ view: V) -> CGFloat {
            let host = NSHostingView(rootView: view.fixedSize())
            host.frame = NSRect(x: 0, y: 0, width: 4000, height: 200)
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.width
        }
        func same<A: View, B: View>(_ a: A, _ b: B) -> Bool {
            abs(width(a) - width(b)) < 0.5
        }

        // The references must be told apart for the comparisons to mean anything.
        #expect(!same(Text(verbatim: "Startseite"), Text(verbatim: "home.title")))
        #expect(!same(Text(verbatim: "Hallo 7"), Text(verbatim: "greeting 7")))

        #expect(same(Text("home.title"), Text(verbatim: "Startseite")))
        #expect(same(Text("greeting \(7)"), Text(verbatim: "Hallo 7")))
        #expect(same(Button("home.title") {}, Button(action: {}) { Text(verbatim: "Startseite") }))
        #expect(same(Label("home.title", systemImage: "house"), Label { Text(verbatim: "Startseite") } icon: { Image(systemName: "house") }))
        // Placeholders that do not match: the shipped text, formatted by SwiftUI.
        #expect(same(Text("bad \(7)"), Text(verbatim: "bad 7")))
        // A percent sign in text SwiftUI does not format, and in text it does.
        #expect(same(Text("deal"), Text(verbatim: "20% sparen")))
        #expect(same(Text("deals \(7)"), Text(verbatim: "deals 7")))
        // Markdown is parsed like Foundation parses a shipped string.
        #expect(same(Text("md"), Text("**Start**seite")))
        #expect(!same(Text("md"), Text(verbatim: "Startseite")))
        // An explicit locale takes a private entry point and keeps the shipped text.
        #expect(same(Text("home.title").environment(\.locale, Locale(identifier: "de")), Text(verbatim: "home.title")))
        // The helper works everywhere.
        #expect(same(LocalizeMe.text("home.title"), Text(verbatim: "Startseite")))
    }
}
#endif
