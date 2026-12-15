# Changelog

## 1.2.0

- With `reportMissingKeys` on (it is off by default), key reports now include
  the app's keys the live release does not have, so the app showed its own
  text. Each is sent once per launch with that text, unformatted, and only at
  `.full` consent. The Mobile SDK tab lists them with why the release left each
  one out, and can add the ones the project lacks.
- If you turn reports on and pass `LocalizeMe.string(_:fallback:)` a fallback
  with user data already in it, pass the template instead.

## 1.1.0

- Plurals over the air. Approved plural forms (`<key>_one`, `<key>_other`…)
  now reach `NSLocalizedString`, SwiftUI's `Text("key \(n)")`, the typed
  accessors and `LocalizeMe.localizedString(forKey:arguments:)`, with
  Foundation still choosing the form. A plural with a missing form, other
  placeholders or several variables keeps its shipped strings. See "Plurals"
  in the README.

## 1.0.0

- The first stable release. From here on, only a new major version breaks
  source compatibility.
- Consent levels for apps that ask the user first (Usercentrics, OneTrust,
  Didomi…): full, strings only, and off, set in the configuration and with
  `LocalizeMe.setConsent`. See "Consent" in the README.
- **Source-breaking:** a new error kind, `LocalizeMeError.Kind.consentOff`, for checks skipped while
  consent is off. A `switch`/`when` that lists every kind needs a branch for it.
