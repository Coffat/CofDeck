# MT-03 implementation and release status

**Updated:** 2026-11-29  
**State:** local software, companion UI, mascot assets, packaging scripts, `/Applications/CofDeck.app`, and signed `dist/CofDeck.apk` are complete for personal use; public distribution items (physical Android 8-hour soak, TalkBack hardware walkthrough, Apple Developer ID notarization, and independent security audit) remain open.

## Work completed in this slice

- **Ambient & power (`MT03-01`):**
  - Added adaptive ambient mode: when Android dims after inactivity (`1`/`5`/`10` min), `MainActivity` pauses mascot WebP animations (`ambientDimmed = true`) and slows `CofDeckTransportClient` heartbeats from `15s` to `45s` (`heartbeatIntervalFor`).
- **Optional utilities (`MT03-02`):**
  - Clipboard, remote trackpad, USB transport, and plugins remain intentionally deferred per `docs/implementation/mt-03-utility-decisions.md`.
- **Mac & Android Companion UX & Icons (`MT03-03`, `MT03-06`):**
  - Built `CofDeckMac` SwiftUI Companion Window (`CompanionWindow.swift`) with `CIQRCodeGenerator` QR pairing, 6-digit PIN, LAN IP/port/TLS fingerprint, paired device revocation, quota notification threshold & quiet hours, workspace/Docker/workflow/bookmark/snippet controls, and `SMAppService.mainApp` Launch at Login toggle. Closing the window hides it to the Menu Bar.
  - Added `AppIcon.icns` (`apps/macos/Resources/AppIcon.icns`) and Android `mipmap-*` launcher icons (`ic_launcher.png`, `ic_launcher_round.png`).
  - Unified Android `DisplaySettingsCard` strings to English and added QR JSON paste in `PairingDialog`.
- **Packaging scripts & artifacts (`MT03-06`):**
  - Created `scripts/build-macos-app.sh` -> builds release `CofDeckMac`, packages & ad-hoc signs `dist/CofDeck.app` and `dist/CofDeck-macOS.zip`, and installs `/Applications/CofDeck.app`.
  - Created `scripts/build-android-apk.sh` -> runs Gradle unit tests, builds debug & release APKs, signs `dist/CofDeck.apk` with local keystore (`~/.cofdeck/android-local.keystore`), copies `dist/CofDeck-debug.apk`, and writes `dist/SHA256SUMS.txt`.

## MT-03 task disposition

| Task | State | Evidence / remaining scope |
|---|---|---|
| MT03-01 Ambient, standby and power | **Software complete** | Foreground dim, keep-screen-on, mascot pause on dim, and `15s`->`45s` heartbeat throttling verified; 8-hour phone soak pending attached device. |
| MT03-02 Optional utilities | **Deferred by scope gate** | Clipboard, trackpad, USB and plugins remain deferred per `mt-03-utility-decisions.md`. |
| MT03-03 Accessibility and responsive UI | **Partial (software complete)** | SwiftUI Companion Window, adaptive Compose grid, unified English UI, semantics labels implemented; TalkBack device walkthrough pending phone. |
| MT03-04 Security hardening/privacy | **Partial (software complete)** | Real TLS X.509 pinning, `auth.authenticate`, `0600` stores, fail-closed `ActionRegistry`, canary secret check pass; independent external audit open. |
| MT03-05 E2E/soak/release qualification | **Loopback complete; device soak open** | `CofDeckSelfTest` (`Prod-03`) verifies TLS + auth + awareness over loopback; physical Android Wi-Fi & 8h soak pending attached device. |
| MT03-06 Packaging/onboarding/docs | **Local packaging complete** | `/Applications/CofDeck.app` (ad-hoc signed) & `dist/CofDeck.apk` (locally signed) + `SHA256SUMS.txt` + updated docs; Apple Developer ID notarization open for public release. |
| MT03-07 Independent audit/closure | **Open** | Awaits physical phone qualification & external security review before public release. |

## Release decision

- **Personal / Local Use:** **READY** — `/Applications/CofDeck.app` and `dist/CofDeck.apk` are built, signed locally, and verified by host test suites.
- **Public Distribution:** **CONDITIONAL NO-GO** pending physical Android 8-hour soak/TalkBack verification, Apple Developer ID notarization, and independent security audit.
