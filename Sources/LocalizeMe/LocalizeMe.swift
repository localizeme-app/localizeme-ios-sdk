import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Over-the-air translations from LocalizeMe.
///
/// ```swift
/// LocalizeMe.start(sdkKey: "lzs_…")   // from the project's Mobile SDK tab
/// ```
///
/// After that, `NSLocalizedString`, `Bundle.main.localizedString(forKey:value:table:)`,
/// `Bundle.main.localizedAttributedString(forKey:value:table:)` and the SwiftUI
/// views that take a `LocalizedStringKey` (`Text("key")`, `Text("key \(n)")`,
/// `Button("key")`, `Label`, `.navigationTitle`) return the latest approved
/// strings for the language the app is showing, falling back to what the app
/// shipped with. Plurals included: their approved forms are served through a
/// `.stringsdict` the SDK writes, so Foundation still picks the form.
///
/// Not intercepted, because they use private Foundation entry points and the
/// SDK only touches public API: `String(localized:)`, `LocalizedStringResource`
/// and `Text(LocalizedStringResource)`, `AttributedString(localized:)`, a
/// `Text` that sets `.environment(\.locale, …)`, strings in other bundles
/// (including `Bundle.module`). Use `localizedString(forKey:table:)` or
/// `text(_:table:)` there.
///
/// An OTA value whose placeholders differ from the shipped string's is never
/// shown. The SDK checks for changes on launch and when the app returns to
/// the foreground, and applies them on the next launch unless
/// `applyImmediately` is set or `applyNow()` is called.
public enum LocalizeMe {
    private static let lock = NSLock()
    private static var client: Client?

    /// Start with just a key and the defaults.
    public static func start(sdkKey: String) {
        start(LocalizeMeConfiguration(sdkKey: sdkKey))
    }

    public static func start(_ configuration: LocalizeMeConfiguration) {
        var configuration = configuration
        lock.lock()
        if let pendingConsent { configuration.consent = pendingConsent }
        pendingConsent = nil
        lock.unlock()
        let client = Client(configuration: configuration)
        install(client)
    }

    /// Called on the main thread whenever a new version arrives, with its
    /// version number. With `applyImmediately` off, the strings are staged;
    /// call `applyNow()` from here to swap them in and re-render.
    ///
    /// Computed over locked storage on purpose: an app in the Swift 6
    /// language mode cannot touch a stored `static var` of another module,
    /// which it sees as unprotected shared state.
    public static var onUpdate: ((Int) -> Void)? {
        get {
            lock.lock(); defer { lock.unlock() }
            return updateHandler
        }
        set {
            lock.lock(); defer { lock.unlock() }
            updateHandler = newValue
            client?.onUpdate = newValue
        }
    }

    private static var updateHandler: ((Int) -> Void)?

    /// Check for new strings now, ignoring the minimum interval.
    public static func check(completion: ((Result<LocalizeMeCheckOutcome, LocalizeMeError>) -> Void)? = nil) {
        guard let client = current else {
            completion?(.failure(LocalizeMeError(kind: .notStarted, message: "call LocalizeMe.start first")))
            return
        }
        client.check(force: true, completion: completion)
    }

    /// Swap a staged version in without waiting for the next launch. Returns
    /// once the new strings are live, so the caller can re-render right after;
    /// true when something changed. Does not call `onUpdate`.
    @discardableResult
    public static func applyNow() -> Bool {
        current?.applyNow() ?? false
    }

    /// Whether a newer version is downloaded and waiting.
    public static var hasStagedUpdate: Bool {
        current?.hasStagedUpdate ?? false
    }

    /// What the SDK may do, for apps that ask the user first. Call it whenever
    /// the consent tool reports a change; it applies from the next request.
    /// Called before `start`, it is kept and wins over the configuration's
    /// `consent`.
    ///
    /// ```swift
    /// LocalizeMe.setConsent(granted ? .full : .stringsOnly)
    /// ```
    public static func setConsent(_ level: LocalizeMeConsent) {
        lock.lock()
        let client = self.client
        if client == nil { pendingConsent = level }
        lock.unlock()
        client?.setConsent(level)
    }

    /// The consent the SDK is working under: the last `setConsent`, else the
    /// configuration's.
    public static var consent: LocalizeMeConsent {
        lock.lock(); defer { lock.unlock() }
        return client?.consent ?? pendingConsent ?? .full
    }

    private static var pendingConsent: LocalizeMeConsent?

    /// Show this language instead of the one the app is showing. `nil` follows
    /// the app again.
    public static func setLanguage(_ code: String?) {
        current?.setLanguage(code)
    }

    // MARK: Lookups

    /// The string to show for `key`: the approved OTA value when there is one
    /// whose placeholders match the shipped string's, otherwise the shipped
    /// string from `Bundle.main`, as `NSLocalizedString` returns it. For the
    /// call sites the interception does not reach: `String(localized:)`,
    /// `LocalizedStringResource`, `AttributedString(localized:)`, a `Text`
    /// with an explicit locale and other bundles. For a plural it returns the
    /// string Foundation applies the plural rules to, OTA forms or shipped.
    public static func localizedString(forKey key: String, table: String? = nil) -> String {
        lookUp(key, table: table, formatted: false)
    }

    private static func lookUp(_ key: String, table: String?, formatted: Bool) -> String {
        let client = current
        if let client {
            if let plural = client.pluralString(forKey: key, table: table) { return plural }
            if let ota = client.string(forKey: key),
               client.isSafe(key: key, value: nil, table: table, ota: ota, formatted: formatted) { return ota }
        }
        let shipped = Swizzle.shippedString(bundle: client?.appBundle ?? .main, key: key, value: nil, table: table)
        if shipped != key { client?.noteFallback(key, table: table, shipped: shipped) }
        return shipped
    }

    /// `localizedString(forKey:table:)` with `arguments` formatted in, the way
    /// `String(format:locale:arguments:)` does it for the current locale.
    public static func localizedString(forKey key: String, table: String? = nil, arguments: CVarArg...) -> String {
        String(format: lookUp(key, table: table, formatted: true), locale: Locale.current, arguments: arguments)
    }

    #if canImport(SwiftUI)
    /// A `Text` showing `localizedString(forKey:table:)` verbatim, for the
    /// places where `Text("key")` is not intercepted.
    public static func text(_ key: String, table: String? = nil) -> SwiftUI.Text {
        Text(verbatim: localizedString(forKey: key, table: table))
    }
    #endif

    /// The raw OTA value for a key, or `nil` when the app should use its own.
    /// Not checked against any shipped string: format it only with the
    /// arguments the dashboard's value takes.
    ///
    /// The property accessors the LocalizeMeStrings plugin generates call this,
    /// so its signature is part of what generated code depends on.
    public static func string(_ key: String) -> String? {
        current?.string(forKey: key)
    }

    /// The OTA value for a key, or `fallback`, which also wins when the OTA
    /// value's placeholders differ from its own. A percent sign in ordinary
    /// text, like `50% off`, is not taken for a placeholder.
    public static func string(_ key: String, fallback: String) -> String {
        string(key, fallback: fallback, formatted: false)
    }

    /// `string(_:fallback:)` for a result you format. With `formatted` true
    /// every `%` counts, so an OTA value with a stray one is not used even
    /// where the fallback has no placeholders.
    ///
    /// The function accessors the LocalizeMeStrings plugin generates call this
    /// with the shipped string, so its signature is part of what generated
    /// code depends on.
    public static func string(_ key: String, fallback: String, formatted: Bool) -> String {
        // A plural the accessor looked up: the OTA forms, with their rules.
        if let plural = current?.pluralString(forKey: key, format: fallback) { return plural }
        guard let ota = current?.string(forKey: key) else {
            current?.noteFallback(key, table: nil, shipped: fallback)
            return fallback
        }
        let safe = formatted
            ? FormatSpecifiers.compatible(ota, fallback)
            : FormatSpecifiers.compatibleUnformatted(ota, fallback, key: key)
        return safe ? ota : fallback
    }

    /// The version of the strings in use, 0 before anything has been downloaded.
    public static var version: Int {
        current?.version ?? 0
    }

    /// The language the live strings are in, if any.
    public static var language: String? {
        current?.language
    }

    // MARK: Internal

    static var current: Client? {
        lock.lock(); defer { lock.unlock() }
        return client
    }

    static func install(_ client: Client) {
        // One critical section, so a handler set meanwhile cannot miss the client.
        lock.lock()
        client.onUpdate = updateHandler
        self.client = client
        // A setConsent that arrived after start() read the pending level.
        let late = pendingConsent
        pendingConsent = nil
        lock.unlock()
        if let late { client.setConsent(late) }
        client.start()
    }

    static func reset() {
        lock.lock()
        client = nil
        pendingConsent = nil
        lock.unlock()
    }
}
