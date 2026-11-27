# Deafference Mobile

Flutter app for Android and iOS that helps hearing staff and Deaf visitors talk at a counter
(clinic, pharmacy, service desk). It works fully offline, and nothing about the person using it
leaves the device.

- **Speak or type → signing avatar.** Staff speak (on-device speech recognition) or type. A phrase
  that matches the Deaf-reviewed library is signed by the 3D avatar, with captions.
- **Sign → text.** The visitor signs single words to the camera. The on-device recognizer reads
  them and builds a sentence, which staff can read or play aloud.

This is a **pilot build**, not a translator. It signs phrases from a curated library and refuses to
guess when it is unsure. Until a Deaf-reviewed release is published, it runs on the bundled
**prototype** library: 250 English words from a research dataset, labelled as unreviewed on every
screen that plays them.

## Status

| Area | State |
|---|---|
| Speech → sign (release phrases, EN/AR) | Implemented; needs a published release from the web app |
| Speech → sign (prototype words, EN only) | Implemented, bundled |
| Sign → text (250 ASL words) | Implemented, bundled; accuracy shown in-app |
| Offline, no telemetry, on-device speech | Enforced in code (see [PRIVACY.md](PRIVACY.md)) |
| Store release | Blocked on avatar and motion-data licences, and the first Deaf-reviewed release |

## How it works

```
Flutter app (all UI, state, speech, matching, content sync)
  │  protocol v1 (JSON over a JavaScript channel)
  ▼
WebView ── http://127.0.0.1:<random port>/<128-bit token>/player/   (loopback, offline)
  ├─ avatar stage: three.js + the web engine (sequencing, transitions, release clips)
  └─ camera reader: MediaPipe Holistic (WASM) + the landmark recognizer
```

The player in `player/` is built from the web repo's engine (`Deafference-my-vision-fatima`) at a
pinned commit, so web and mobile sign the same way. Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Setup (once)

Prerequisites: Flutter stable (3.27 or newer), Android Studio with an Android SDK, and Xcode on a Mac
for iOS builds. Node 22 is needed only to rebuild the player.

```powershell
# Windows, from the repository root
powershell -ExecutionPolicy Bypass -File tool/setup.ps1
```

```bash
# macOS or Linux
tool/setup.sh
```

The script runs `flutter create` for the Android and iOS projects (only if they are missing),
applies the platform settings (`tool/configure_platforms.dart`: permissions, usage strings,
loopback-only cleartext, minSdk 24, iOS 16.4, privacy manifest), then `dart fix`, `dart format`,
`flutter analyze` and `flutter test`. Commit the generated `android/` and `ios/` folders.

On iOS, if the script reports that `PrivacyInfo.xcprivacy` could not be added automatically, add
`ios/Runner/PrivacyInfo.xcprivacy` to the Runner target in Xcode.

## Run

```bash
# Fully offline: bundled prototype plus any release already on the device.
flutter run

# With content updates from the public release API (GET only, no identifiers).
flutter run --dart-define=DFX_API_BASE=https://your-deafference-host
```

| `--dart-define` | Default | Meaning |
|---|---|---|
| `DFX_API_BASE` | empty (updates off) | https origin of the web app's public API |
| `DFX_SIGN_LANGUAGE` | `ASL` | Release channel (`ASL`, `ArSL`, `JSL`) |

## Test

```bash
flutter analyze
flutter test                       # matcher parity with the web, manifest, sync, server, player, UI

cd player && npm ci
npm i --no-save playwright && npx playwright install chromium
npm run smoke                      # the built player headless: clips, coverage rule, camera, recognizer parity
```

CI (`.github/workflows/ci.yml`) runs all of this on every push, plus Android and unsigned iOS builds.

## Updating the engine or bundled assets

```bash
WEB_REPO=../Deafference-my-vision-fatima tool/build_player.sh
WEB_REPO=../Deafference-my-vision-fatima node tool/gen_matcher_fixtures.mjs   # if the web matcher changed
```

Then commit `assets/player/`, `player/ENGINE_VERSION`, `player/fixtures/` and `test/fixtures/`.

## Repository layout

```
lib/core/          config, named errors, local diagnostics, theme tokens, EN/AR strings, icons
lib/domain/        phrase matcher (port of the web matcher) and the release manifest model
lib/data/          release API client, content store (sha256, atomic activation), settings
lib/speech/        on-device speech recognition and text-to-speech
lib/player/        protocol v1, loopback asset server, web view host, player controller
lib/features/      counter, phrasebook, sign to me (camera), settings, diagnostics
lib/ui/            buttons, bezel cards, banners, badges
player/            the WebView page (TypeScript), built into assets/player/
tool/              setup, platform configuration, player build, fixture generators
test/              unit, parity and widget tests; fixtures generated from the web code
```

## Privacy

No account, no analytics, no crash reporting, no telemetry. Speech is recognised on the device,
camera frames stay in the web view's memory, and the only network call is an optional GET for
content releases. See [PRIVACY.md](PRIVACY.md).

## Licences

App code: proprietary (Deafference). Bundled third-party assets are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The avatar and the prototype motion and recognizer
data are cleared for pilot testing only; confirm their licences before any store submission.
