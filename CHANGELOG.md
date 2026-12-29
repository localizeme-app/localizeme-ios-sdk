# Changelog

## 1.3.0

- A translation with a percent sign in ordinary text, like `50% off`, is no
  longer refused. The sign was taken for a placeholder, so the app kept its
  shipped string and the dashboard got a `format_mismatch` report. Text that is
  formatted (`%d%% off`, `Text("key \(n)")`, plurals, the typed accessors with
  arguments) is checked as strictly as before.
- `NSLocalizedString("key", value: "Hi %@", comment: "")` shows the live
  string when no table of the app has the key. Its placeholders are now
  compared with the default value; before, any placeholder ruled it out.
- `LocalizeMe.string(_:fallback:formatted:)`: pass `formatted: true` when you
  format the result.

## 1.2.1

- A language that is in the release but not downloaded yet shows the app's own
  strings until it is. The SDK used to answer in another language it had on
  disk, most often English, which covered the app's own translation after a
  language switch, for as long as the device was offline. A language the
  release does not have still shows the next one in the device's list.
- `LocalizeMe.setLanguage` has swapped the strings when it returns, so you can
  redraw right after it. It reads the language's strings from disk on the
  calling thread, as `start` does.
- A language picked while a check is downloading another one is downloaded
  right after it, not at the next check.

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
