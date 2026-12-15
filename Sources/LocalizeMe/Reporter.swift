import Foundation

/// Buffers what the SDK wants to tell the dashboard and sends it with the
/// next check, so reporting never costs a request of its own on launch.
final class Reporter {
    static let maxErrorsPerLaunch = 20
    static let maxMissingKeysPerLaunch = 200
    static let maxFallbackKeysPerLaunch = 500
    /// The server keeps this much of a text; there is no use sending more.
    static let maxFallbackValueLength = 1000

    private let lock = NSLock()
    private var errors: [[String: String]] = []
    private var seenErrorTypes: Set<String> = []
    private var missing: [String: [String: String]] = [:]
    private var fallback: [String: [String: String]] = [:]
    /// Every fallback key recorded since launch, sent or not: each is reported once per launch.
    private var seenFallback: Set<String> = []
    private var enabled = true

    /// Off below full consent: nothing is recorded, and what was buffered is dropped.
    func setEnabled(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        enabled = on
        if !on {
            errors = []
            seenErrorTypes = []
            missing = [:]
            fallback = [:]
            seenFallback = []
        }
    }

    func recordError(_ error: LocalizeMeError) {
        lock.lock(); defer { lock.unlock() }
        guard enabled else { return }
        // One report per type per launch: a failing cache read would otherwise
        // report once per string lookup. A placeholder mismatch is about one
        // key, so those count per key.
        let id = error.kind == .formatMismatch ? "\(error.kind.rawValue)\u{0}\(error.message)" : error.kind.rawValue
        guard !seenErrorTypes.contains(id), errors.count < Reporter.maxErrorsPerLaunch else { return }
        seenErrorTypes.insert(id)
        errors.append(["type": error.kind.rawValue, "message": String(error.message.prefix(500))])
    }

    func recordMissingKey(_ key: String, language: String?) {
        lock.lock(); defer { lock.unlock() }
        guard enabled, missing.count < Reporter.maxMissingKeysPerLaunch else { return }
        let id = "\(language ?? "")\u{0}\(key)"
        if missing[id] == nil {
            var entry = ["key": key]
            if let language { entry["language"] = language }
            missing[id] = entry
        }
    }

    /// A key the live strings did not have, so the app showed `value`, its
    /// own text for it, unformatted. Once per key and language per launch.
    func recordFallbackKey(_ key: String, language: String, value: String) {
        lock.lock(); defer { lock.unlock() }
        let id = "\(language)\u{0}\(key)"
        guard enabled, !seenFallback.contains(id), seenFallback.count < Reporter.maxFallbackKeysPerLaunch else { return }
        seenFallback.insert(id)
        fallback[id] = ["key": key, "language": language, "value": String(value.prefix(Reporter.maxFallbackValueLength))]
    }

    /// Everything buffered, cleared. Put it back with `restore` if sending fails.
    func drain() -> Report {
        lock.lock(); defer { lock.unlock() }
        let out = Report(errors: errors, missingKeys: Array(missing.values), fallbackKeys: Array(fallback.values))
        errors = []
        missing = [:]
        fallback = [:]
        return out
    }

    func restore(_ report: Report) {
        lock.lock(); defer { lock.unlock() }
        guard enabled else { return }
        errors = report.errors + errors
        for entry in report.missingKeys {
            let id = "\(entry["language"] ?? "")\u{0}\(entry["key"] ?? "")"
            if missing[id] == nil { missing[id] = entry }
        }
        for entry in report.fallbackKeys {
            let id = "\(entry["language"] ?? "")\u{0}\(entry["key"] ?? "")"
            if fallback[id] == nil { fallback[id] = entry }
        }
    }

    var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return errors.isEmpty && missing.isEmpty && fallback.isEmpty
    }

    struct Report {
        var errors: [[String: String]] = []
        var missingKeys: [[String: String]] = []
        var fallbackKeys: [[String: String]] = []
    }
}
