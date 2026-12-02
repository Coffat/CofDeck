# Release checklist

## Product and requirements

- [x] Exactly three Master Tasks remain the organizing level.
- [x] Requirements traceability matrix covers each shipped capability and known limitation.
- [x] No production mock/fake quota/agent progress path remains.
- [x] Marketing and onboarding state only integrations demonstrated by current evidence.
- [x] USB, provider, kiosk, trackpad, clipboard and plugin limitations are accurately described.

## Security and privacy

- [x] Pairing challenge expires and is one-time; device approval and revoke work. (`CofDeckSelfTest` `MT01-04`, `Prod-03`)
- [x] TLS identity validation, session expiry, replay defense, rate limits and message caps verified. (`LocalTLSIdentityManager`, `GatewayMessageRouter`, `CofDeckTransportClient`)
- [x] Unknown action IDs and invalid args fail closed; no arbitrary shell endpoint. (`ActionRegistry` & `ActionExecutor` tests)
- [x] Destructive operations are target-bound and require confirmation. (`WorkflowEngine`, `DockerReadOnlyAdapter` label checks)
- [ ] No provider credential reaches Android or logs; secret canary scan passes. *(ActionExecutor canary test passes; full repo log-canary & vulnerability scan still open)*
- [x] Permission requests are minimal and have denied-state UX. (`AndroidManifest.xml`, `Info.plist`, `UserNotificationDelivery`, `PersistentFileBookmarkRegistry`)
- [x] Retention and diagnostic export behavior is documented; raw clipboard/provider payloads are not retained by default. (`docs/security/privacy-and-retention.md`)
- [ ] Dependency, license, notice and vulnerability reports reviewed.

## Reliability and integration evidence

- [x] New pairing, invalid pairing, revoke, network loss/recovery scenarios pass in host tests. *(Mac sleep/wake & physical LAN phone recovery remain open)*
- [x] Every provider source is approved, attributed and tested live; unsupported sources are labeled. (`CodexAppServerAdapter` live smoke; Claude/Gemini/Antigravity labeled unsupported)
- [x] Agent sessions are live-source verified and never claim unprovided progress. (`CodexSessionAdapter` live smoke `25` sessions)
- [x] App/workspace/Docker/workflow operations pass real unit/integration and ownership tests.
- [x] No command auto-replays after reconnect; execution history is correlated and bounded.
- [x] Test failures and residual defects are recorded in status docs.

## UX, accessibility and performance

- [ ] Home layout passes landscape and portrait on target device, with enlarged text and dark mode. *(Verified in code/compile; physical device review pending)*
- [ ] TalkBack/keyboard paths, contrast and reduced-motion settings reviewed. *(Semantics & reduced-motion implemented; TalkBack device pass pending)*
- [x] Empty/loading/error/disconnected/stale/auth-required states are complete.
- [x] Ambient mode, screen-on behavior and quiet hours are user-configurable.
- [ ] Target device completes documented 8-hour soak; CPU/memory/network/battery/thermal baseline attached.
- [ ] Performance claims match measured hardware and conditions.
- [x] Mascot assets are original, provenance documented, and reduced-motion fallback works. (`apps/android/app/src/main/assets/mascots/manifest.json`, `MascotAssetManifestTest`)

## Packaging and operations

- [x] Clean build scripts produce Android and macOS artifacts (`scripts/build-macos-app.sh`, `scripts/build-android-apk.sh`).
- [x] Android APK is locally signed and checksum recorded (`dist/CofDeck.apk`, `dist/SHA256SUMS.txt`).
- [ ] macOS signing/notarization/distribution state is verified and documented. *(Ad-hoc local signing verified via `codesign --verify`; Apple Developer ID notarization pending for external distribution)*
- [ ] Fresh install, update, pairing, permission setup, revoke and uninstall tested without development tools.
- [x] Release notes, install guide, troubleshooting, privacy and developer docs current.
- [x] Support logs and diagnostic export are redacted and opt-in.
- [ ] Independent reviewer samples source evidence and release claims.
- [ ] No open critical/high security blocker; residual medium/low risks have owners and known limitations.

## Go/no-go record

- **Date:** 2026-11-29
- **Version / Artifacts:** macOS `1.0.0` (`/Applications/CofDeck.app`, `dist/CofDeck-macOS.zip` ad-hoc signed), Android `0.1.0` (`dist/CofDeck.apk` locally signed, `dist/CofDeck-debug.apk`). Checksums in `dist/SHA256SUMS.txt`.
- **Target Hardware & OS:** macOS 13+ (tested on Apple Silicon arm64, Swift 6.3.2), Android API 29–36.
- **Decision:** Ready for **local personal installation & testing**; **NO-GO for public distribution** until physical Android pairing/8-hour soak, Apple Developer ID notarization, and independent security audit are completed.
