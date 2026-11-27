# TODOs

Ordered by what blocks what. Risk IDs refer to the design doc's risk register.

## Before any store submission

- [ ] **R1** Written licence confirmation for the avatar (RenderPeople) and the GISLR-derived motion
      and recognizer data. Until then: pilot builds only (TestFlight, Play internal testing).
- [ ] Publish the first Deaf-reviewed release from the web app, then turn on `DFX_API_BASE` in
      pilot builds. Today the app runs on the unreviewed prototype library.
- [ ] Privacy review of camera-based sign reading (PRIVACY.md is the input).

## Verify on real devices (nothing here is measured yet)

- [ ] Avatar ready time from bundled assets (target under 2 s) and signing frame rate (target 30 fps)
      on a mid-range Android phone and an older iPhone.
- [ ] Holistic in the web view: frame rate on mid-range phones (**R5**). The 8 fps guard pauses
      reading below that; if typical devices hit it, move to native MediaPipe.
- [ ] iOS: `getUserMedia` from the loopback page in WKWebView (secure-context treatment of
      `http://127.0.0.1`), the camera permission prompt, and inline playback.
- [ ] Android: which devices have on-device Arabic recognition (ar-LB, ar-JO, ar-SA); confirm the
      system recognizer does not fall back to the network with `EXTRA_PREFER_OFFLINE` (**R4**).
- [ ] Memory with the web view kept alive plus Holistic loaded (**R8**); drop the non-SIMD WASM if
      every target device supports SIMD.

## Product and quality

- [ ] The matcher is the web's character-bigram matcher, ported exactly for parity. It scores
      unrelated sentences surprisingly high (for example "the weather is nice today" scores 0.5
      against "Where does it hurt?"). The suggestion band keeps it from signing them, but a better
      matcher (token-level, per-language) should replace it on web and mobile together.
- [ ] Localise the iOS permission prompts (InfoPlist.strings for Arabic).
- [ ] Read the system font scale and reduced-motion state in the player page too (the app already
      sends reduced motion; the page's own CSS animations are minimal).
- [ ] Accessibility pass with TalkBack and VoiceOver in both languages.

## Engineering

- [ ] **R7** Extract the engine into a package that the web app and this player import at the same
      version; publish the player bundle from the web repo's CI.
- [ ] Add `minClientVersion` to the release manifest before any breaking schema change (**R10**).
- [ ] Release signing and store upload automation (out of scope for pilot builds).
- [ ] Device registration and organisations once the tenancy API exists.
