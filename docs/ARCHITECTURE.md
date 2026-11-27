# Architecture

Design source: "Deafference Mobile: Web App Analysis & Flutter System Design" (sections 7 to 11,
plan reviews D1 to D4 and E1 to E4). This file describes what was built.

## Principles

1. **Offline first, nothing leaves the device.** The app works with no network. The only request it
   can make is a GET for content releases, with no cookies, identifiers or user content.
2. **One engine.** Signing and sign reading run the web engine inside a WebView, built from the web
   repo at a pinned commit. No second implementation to drift (risk R7).
3. **Refuse to guess.** The matcher signs only above the release's threshold (0.55), suggests
   between 0.30 and the threshold, and refuses below 0.30 (risk R2).
4. **Honest labels.** Prototype content is marked on every surface that plays it (risk R3).
5. **Plain Flutter.** ChangeNotifier controllers, an InheritedWidget for dependencies, no code
   generation, few packages (risk R12).

## Modules

| Path | Responsibility |
|---|---|
| `lib/core/config.dart` | `--dart-define` configuration and fixed limits |
| `lib/core/errors.dart` | Sealed `DfxException` family with stable codes (E4) |
| `lib/core/diagnostics.dart` | Local ring buffer of the last 50 errors plus facts (E2) |
| `lib/core/l10n/` | Hand-written English and Arabic strings (E3) |
| `lib/core/theme/` | Tokens (Ink, Paper, Signal, spacing, radii, motion) and ThemeData |
| `lib/domain/matching/` | `normalizeText` and `PhraseMatcher`: a port of the web matcher, parity-tested |
| `lib/domain/library/manifest.dart` | `deafference.library.v1` model with strict validation |
| `lib/data/library/release_api.dart` | Pointer, manifest and clip downloads: capped, https only, no redirects |
| `lib/data/library/content_store.dart` | Staging, sha256 checks, atomic activation, fallback, pruning |
| `lib/data/library/library_repository.dart` | Active library, single-flight sync, daily auto check |
| `lib/speech/` | On-device speech recognition and text-to-speech behind interfaces |
| `lib/player/player_protocol.dart` | Protocol v1 commands and events (mirror of `player/src/protocol.ts`) |
| `lib/player/asset_server.dart` | Loopback HTTP server for the player and the release clips |
| `lib/player/player_controller.dart` | Web view lifecycle, heartbeat watchdog, playback and camera state |
| `lib/features/` | Counter, phrasebook, sign to me, settings, diagnostics |
| `player/` | The WebView page in TypeScript: bridge, stage, release clips, camera reader |

## Flows

**Speak or type → sign.** `CounterController` takes the final transcript (or typed text, capped at
500 characters). With a release installed, `PhraseMatcher` ranks the phrases in the input language:
a confident match plays the phrase's verified clips (`playClips`), an unsure one offers up to three
suggestions and plays nothing, a weak one is refused. Without a release, English text goes to the
engine's word lookup (`playText`) and Arabic is refused with an explanation.

**Sign → text.** The camera starts only on a tap. The page runs Holistic and the recognizer, segments
takes hands-free and reports results as sure, choose or retry. Accepted words build the sentence;
staff can play it through on-device text-to-speech. The camera stops when the tab is left or the
app goes to the background.

**Release sync.** `GET /api/v1/releases/current?lang=ASL` with `If-None-Match` (304 when current,
404 when nothing is published). A new pointer downloads the manifest (2 MB cap, sha256 must equal the
pointer), validates it, downloads each playable clip (500 KB cap, sha256 checked when published)
into a staging folder, then renames the folder into place and switches `active.json` by rename.
Any failure leaves the current release untouched. The previous release stays as the fallback.

## Player protocol v1

Commands (Flutter → page, via `window.dfx.receive(json)`): `init`, `setStage`, `setReducedMotion`,
`playText`, `playGlosses`, `playClips`, `replay`, `stop`, `setRate`, `showView`, `camera.start`,
`camera.stop`, `camera.pause`, `camera.resume`, `camera.setHandedness`, `conversation.choose`,
`conversation.reject`, `conversation.dismiss`, `conversation.deleteWord`,
`conversation.deleteLastWord`, `conversation.clear`.

Events (page → Flutter, via the `DfxBridge` channel): `loaded`, `ready`, `heartbeat`, `stage`,
`tokens`, `playback`, `unplayable` (with a stable `code`), `camera`, `model`, `tracking`,
`conversation`, `error`.

Text from the user travels as a JSON string literal inside the injected JavaScript, never as code.
A page with another protocol version is refused.

## Release clips (review decision E1)

| Format | Path in the player | Result |
|---|---|---|
| `json_quat` | Validated `deafference.avatar-motion` file, rotations normalised | Plays |
| `glb` | GLTFLoader, quaternion tracks sampled at the clip fps | Plays |
| `fbx`, unknown | Not downloaded | Text only, with the reason |
| Any, under 90% of its bones on the avatar, or no signing bones | Rejected by the coverage rule | Text only, with the reason |

Clips of one phrase join into one motion with short slerp eases (8 frames) and idle holds; segment
events drive the captions.

## Hardening (review decision E4)

| Failure | Handling |
|---|---|
| Web view stops responding | No heartbeat for 6 s: recreate the web view; after 3 restarts in 2 minutes, show Try again |
| Page never becomes ready | 25 s start timeout, same restart rule |
| Two syncs at once | Single flight: callers share one run |
| Download interrupted, wrong hash, disk full | Staging folder discarded; named error; current release kept |
| Unknown manifest schema | "Update the app"; current release kept |
| Device too slow for sign reading | Under 8 fps for 5 s: reading pauses with `too_slow` |
| Path traversal or a foreign Host on the loopback server | 403 or 404; token per start; GET and HEAD only |
| App goes to the background | Microphone and camera stop |
| Double taps | Actions closer than 400 ms count once |

## Testing

| Layer | Tests |
|---|---|
| Matcher | `test/matcher_parity_test.dart`: 161 normalize cases, 200 score pairs and 419 inputs generated from the web code |
| Manifest | Validation, limits, traversal-proof ids, URL rules, sha256 format |
| Content and sync | Store atomicity, fallback, pruning; repository with a mock API for every failure mode |
| Player | Protocol encoding and decoding; controller with a fake web view: queueing, stale events, watchdog, camera permission |
| Server | Real sockets: token, methods, traversal, Host check, content serving |
| UI | Boot, Arabic RTL, prototype phrasebook, visitor view, settings |
| Built player | `player/scripts/smoke.mjs` in headless Chromium: boot, playback, release clips, coverage rule, camera with a fake device, recognizer parity with PyTorch |

## Known limitations

See [TODOS.md](../TODOS.md).
