# MT-01 implementation status

**Updated:** 2026-11-29  
**State:** software implementation, TLS identity, Mac↔Android auth alignment, host unit/integration tests, and packaged Mac `.app` + Android `.apk` artifacts are complete; physical Android device pairing & sleep/wake hardware soak remain open until tested on an attached phone.

## Completed in this slice

- **Protocol & cross-platform wire alignment (`MT01-03`):**
  - Updated `protocol/dashboard-messages.schema.json` to cover `auth.authenticate`, `snapshot.request`, `connection.revoked`, and `gateway.error` alongside `pairing.hello`, `pairing.challenge`, `pairing.approved`, `action.result`, `system.snapshot`, `capabilities.snapshot`, `connection.heartbeat`, and `agent.sessions`.
  - Aligned Swift `GatewayMessageRouter` (`apps/macos/Sources/CofDeckCore/`) and Kotlin `EnvelopeCodec`, `PairingQrPayloadParser`, and `CofDeckTransportClient` (`apps/android/`) including `"openai"` / `"codex"` provider matching and `app.open` `sessionId` optional argument.
- **Pairing, real TLS identity, trust store, LAN transport & revocation (`MT01-04`):**
  - Mac: added `LocalTLSIdentityManager` (persistent RSA-2048 X.509 certificate + key in `Application Support/CofDeck/tls-identity.p12` with `0600` permissions, SHA-256 colon-hex fingerprint) and configured `LANTransportServer` (`NWProtocolTLS.Options`, TLS >= 1.2, preferred port `8765` with ephemeral fallback, Bonjour `_cofdeck._tcp`).
  - Android: updated `CofDeckTransportClient` to send post-connect `"auth.authenticate"` WebSocket frames, handle `"connection.revoked"` (clear pairing & transition to `PAIRING_REQUIRED`) and `"gateway.error"`, send `"snapshot.request"` on stale recovery, and parse Mac QR JSON (`PairingQrPayloadParser` supporting `<ip>:<port>` and `port:<N>`).
- **Action execution & system monitor (`MT01-05`, `MT01-06`):**
  - Added `PersistentFileBookmarkRegistry` (`0600` JSON in `file-bookmarks.json`) and 1-click bookmark registration in the Mac Companion Window alongside `NSWorkspace` native handlers (`app.open`, `url.open`, `file.open`).
  - Verified native `SystemMonitor`, Android `DashboardStore`, editable grid, and live broadcasts (`broadcastSystemSnapshot`, `broadcastCapabilitiesSnapshot`, `broadcastAgentSessions`).
- **Reconnect & resync (`MT01-07`):**
  - Verified TLS WebSocket handshake, `auth.authenticate`, `snapshot.request`, non-empty `awarenessProvider`, broadcasts, and port fallback in `CofDeckSelfTest` (`Prod-03`).

## Verification

- **Protocol schema:** `python3 -m json.tool protocol/dashboard-messages.schema.json` passed.
- **Swift release + debug build & `CofDeckSelfTest --live-smoke`:** **18 passed, 0 failed** (including `Prod-01`..`Prod-04`).
- **Android Gradle (`./gradlew testDebugUnitTest assembleDebug assembleRelease`):** **BUILD SUCCESSFUL**, all unit tests passed, signed APKs produced at `dist/CofDeck.apk` and `dist/CofDeck-debug.apk`.
- **macOS `.app` bundle (`scripts/build-macos-app.sh`):** assembled, ad-hoc signed, verified with `codesign --verify --deep --strict`, and installed to `/Applications/CofDeck.app`.

## Remaining hardware gates

- Physical Android device (e.g., realme 7) over USB/Wi-Fi is not connected (`adb devices -l` shows 0 devices), so real phone QR pairing, revocation, and sleep/wake LAN recovery soak remain unverified on hardware.

## MT-01 subtask state

| Task | State | Evidence / next action |
|---|---|---|
| MT01-01 Repo/build foundation | Complete (local scripts) | `scripts/build-macos-app.sh` & `scripts/build-android-apk.sh` produce `/Applications/CofDeck.app` & `dist/CofDeck.apk` cleanly. |
| MT01-02 Feasibility spikes | Partial (Mac verified) | macOS APIs/Codex/TLS verified; physical realme 7 ADB/Wi-Fi latency spike awaits connected phone. |
| MT01-03 Protocol contracts | Implemented & verified | Schema + Swift & Android unit tests pass (`18` Swift, Android Gradle suite). |
| MT01-04 Pairing and transport | Implemented & loopback-verified | Real X.509 TLS + `auth.authenticate` + revocation + QR parser verified; physical phone test pending device. |
| MT01-05 Action execution | Implemented & verified | `ActionExecutor` + `PersistentFileBookmarkRegistry` (`0600`) + Mac UI registration + Android launcher tiles. |
| MT01-06 Dashboard/layout | Implemented & verified | `SystemMonitor`, `DashboardStore`, SwiftUI Companion Window, Android Compose UI & `assembleRelease`. |
| MT01-07 Recovery/CI/review | Partial (software verified) | `ReconnectCoordinator`, `SequenceTracker`, `snapshot.request` tested; sleep/wake hardware soak pending phone. |
