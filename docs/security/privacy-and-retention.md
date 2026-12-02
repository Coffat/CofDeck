# CofDeck privacy and retention (implementation status)

## Current behavior verified in source

- **Network & Transport:** Android communicates with Mac exclusively over TLS (`>= 1.2`) WebSocket pinned to the Mac's self-signed X.509 certificate SHA-256 fingerprint (`LocalTLSIdentityManager`, `CofDeckTransportClient`). Discovery via Bonjour/NSD (`_cofdeck._tcp`) is locator-only and contains no keys or PINs.
- **Device Trust & Credentials:** Mac stores paired device keys in `Application Support/CofDeck/trusted-devices.json` and its TLS PKCS#12 identity in `tls-identity.p12` with `0600` POSIX permissions. No provider API keys or cookies are extracted or sent to Android.
- **Codex & Agent Sessions:** `CodexAppServerAdapter` and `CodexSessionAdapter` delegate to the local official `codex` CLI (`thread/list` discards `preview`/`turns` and reduces `cwd` to project basename). `ClaudeHookSessionAdapter` reads passive opt-in hook files only. `Claude`, `Gemini`, and `Antigravity` automatic quota scraping is disabled and marked `unsupported`.
- **Android Storage:** `AndroidManifest.xml` sets `android:allowBackup="false"` and requests only `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, and `CHANGE_WIFI_MULTICAST_STATE` (for local Wi-Fi mDNS discovery; no camera, location, or backup permissions). Display/ambient preferences, dashboard layout (`DashboardStore` with `.bak` rollback), and device pairing identity live locally on device.
- **No Analytics/Telemetry:** Zero external analytics or telemetry endpoints exist.

## Retention & user deletion controls

- **Quota History (`QuotaHistoryStore`):** Persisted locally in `Application Support/CofDeck/quota-history.json` (`0600`) capped at `500` entries with `clearHistory()`.
- **Workflow History (`WorkflowHistoryStore`):** Persisted locally in `workflow-history.json` (`0600`) capped at `200` entries.
- **File Bookmarks (`PersistentFileBookmarkRegistry`):** Fail-closed (`file-bookmarks.json`, `0600`); only directories/files explicitly registered by the Mac user can be opened by `file.open`.
- **Prompt Context (`PromptContextStore`):** Saved locally in `prompt-context.json` (`0600`). App Focus Context Observer (`NSWorkspace`) is opt-in and off by default.
- **Action Audit Log (`ActionExecutor`):** Bounded in-memory audit records with secret-canary protection.

This file reflects actual implemented behavior; an independent external security/privacy audit remains open prior to public distribution.
