# Privacy

Nothing about the person using the app, or about their visitors, leaves the device. There is no
account, no identifier, no analytics, no crash reporting and no telemetry endpoint. The promise is
enforced in code so it can be checked in review.

## Data inventory

| Data | Where it lives | Leaves the device? |
|---|---|---|
| Speech audio | OS recognizer, on-device mode, in memory | No. If a language has no on-device recognizer, the mic stays off for it |
| Transcripts and typed text | App memory for the current exchange | No. Never stored, never logged |
| Camera frames and landmarks | The web view's memory | No. Never stored, never sent |
| The visitor's sentence | App memory; spoken by the OS text-to-speech engine | No. On Android an on-device voice is preferred |
| Settings | Local key-value store | No. Android cloud backup is off |
| Content releases | App support folder | Downloaded only, never uploaded |
| Diagnostics | App memory (last 50 errors, versions) | Only if a person copies the report; it never holds user text |

## Network

- The only request the app can make is `GET` to the release API configured at build time
  (`DFX_API_BASE`): the release pointer, the manifest and clip files. No cookies, no identifiers,
  no user content. Without `DFX_API_BASE` the app makes no network request at all.
- Automatic checks run at most once a day and can be switched off in Settings.
- Downloads are https only, size-capped, sha256-verified and never follow redirects.

## The embedded player

- The web view loads only `http://127.0.0.1:<random port>/<128-bit token>/...` from the app's own
  loopback server. Every other navigation is blocked.
- The page's Content Security Policy allows `'self'` only: no remote scripts, fonts or images.
- The only permission the page can get is the camera, after the OS grants it, and only when the
  person taps Start camera.

## Platform notes

- **iOS**: speech recognition runs with `requiresOnDeviceRecognition`; when on-device recognition is
  not available for a language, recognition fails and the app offers typing instead.
- **Android**: on-device recognition is requested (`EXTRA_PREFER_OFFLINE`). Whether the system
  recognizer can still use the network depends on the device's speech service and installed
  offline language packs; install the offline packs on counter devices.
- **Text-to-speech** uses the OS engine. On Android the app picks a voice that does not need the
  network when one is installed.

## Store disclosures

- App Store privacy label: Data Not Collected. `ios/Runner/PrivacyInfo.xcprivacy` declares no
  tracking and no collected data.
- Google Play Data safety: No data collected, no data shared.

Camera-based sign reading was not covered by the web app's original privacy review; this document
is the input for that review.
