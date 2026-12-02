# CofDeck

CofDeck is a local-first Android control surface and macOS companion for developer workflows. The Mac remains the authority for credentials and action execution; Android is a paired touch client over TLS-pinned WebSocket on your LAN.

## Current implementation status

- Planning package: `docs/planning/`.
- Protocol schemas: `protocol/action-request.schema.json`, `protocol/dashboard-messages.schema.json`, `protocol/observations.schema.json`.
- macOS (`apps/macos/`): Swift package (`CofDeckCore`, `CofDeckMac`, `CofDeckSelfTest`) packaged into `/Applications/CofDeck.app` via `scripts/build-macos-app.sh`.
  - Real self-signed X.509 RSA-2048 TLS identity (`LocalTLSIdentityManager`, `0600` `.p12`), `LANTransportServer` (preferred port `8765`, Bonjour `_cofdeck._tcp`, TLS >= 1.2), `DeviceTrustStore` (`0600`), `GatewayMessageRouter` (`auth.authenticate`, `snapshot.request`, `connection.revoked`, `gateway.error`, no-replay reconnect).
  - Full `awarenessProvider` wiring: `CodexAppServerAdapter` + truthful `.unsupported` status for Claude/Gemini/Antigravity, `CodexSessionAdapter` + `ClaudeHookSessionAdapter`, `GitStatusAdapter` workspaces, persistent `PromptContextStore`, `DockerReadOnlyAdapter`, `WorkflowEngine` + `WorkflowHistoryStore`, `PersistentFileBookmarkRegistry` (`file-bookmarks.json`), and `UNUserNotificationCenter` quota alerts (`15%` low threshold enabled by default + quiet hours).
  - SwiftUI Companion Window + Menu Bar (`NSStatusBar`) with `CIQRCodeGenerator` QR pairing image, PIN, TLS SHA-256 fingerprint, device revocation, Launch at Login (`SMAppService.mainApp`), and bookmark/workspace/snippet management.
- Android (`apps/android/`): Jetpack Compose companion built into `dist/CofDeck.apk` (release, locally signed) and `dist/CofDeck-debug.apk` via `scripts/build-android-apk.sh`.
  - `CofDeckTransportClient` with X.509 SHA-256 pinning, post-connect `auth.authenticate`, `connection.revoked` & `gateway.error` handling, `snapshot.request` resync, `PairingQrPayloadParser` (`<ip>:<port>` & `port:<N>`), adaptive ambient heartbeat (`15s` active / `45s` dimmed).
  - Pre-rendered WebP mascot assets & `manifest.json` (`apps/android/app/src/main/assets/mascots/`) for `Cloo` and `Gemi` across all 10 states including one-shot `celebrating`, respecting reduced motion and ambient dim.
- Packaging & checksums: `scripts/build-macos-app.sh`, `scripts/build-android-apk.sh`, artifacts and `SHA256SUMS.txt` under `dist/`.
- Release readiness: **LOCAL PERSONAL USE READY / PUBLIC RELEASE PENDING HARDWARE SOAK & APPLE NOTARIZATION** — see [MT-01 status](docs/implementation/mt-01-status.md), [MT-02 status](docs/implementation/mt-02-status.md), [MT-03 status](docs/implementation/mt-03-status.md), [privacy/retention status](docs/security/privacy-and-retention.md), and [install/onboarding status](docs/release/install-and-onboarding.md).

## Build & install scripts

- **macOS (`CofDeck.app`)**: `./scripts/build-macos-app.sh` (builds release binary, packages `dist/CofDeck.app` + `dist/CofDeck-macOS.zip`, ad-hoc signs, and installs `/Applications/CofDeck.app`).
- **Android (`.apk`)**: `./scripts/build-android-apk.sh` (runs `./gradlew testDebugUnitTest assembleDebug assembleRelease`, signs `dist/CofDeck.apk` with local keystore, copies `dist/CofDeck-debug.apk`, updates `dist/SHA256SUMS.txt`).
- **Swift tests (Command Line Tools)**: `swift build --scratch-path /tmp/cofdeck-swift-build && /tmp/cofdeck-swift-build/debug/CofDeckSelfTest --live-smoke` from `apps/macos` (`swift test` requires full `Xcode.app` for `XCTest`).

Android baseline is pinned to AGP 9.0.1, Gradle 9.3.0, built-in Kotlin 2.2.10 and Compose BOM 2026.02.01.

## Security boundary

The Android client submits typed action IDs and validated arguments only. Do not add arbitrary shell execution, expose provider credentials, scrape browser/Electron cookies, or trust LAN discovery as authentication. See `docs/planning/06-security-threat-model.md` and `docs/planning/05-data-model-and-protocol.md`.
