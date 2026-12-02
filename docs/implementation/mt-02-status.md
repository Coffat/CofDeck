# MT-02 implementation status

**Updated:** 2026-11-29  
**State:** software implementation, Mac `awarenessProvider` wiring, `UNUserNotificationCenter` integration, Workspace/Docker/Workflow UI, and bespoke WebP mascot assets + `manifest.json` are complete; physical Android device decode/thermal benchmark remains open until tested on hardware.

## Completed in this slice

- **Provider observation & awareness wiring (`MT02-01`, `MT02-02`):**
  - `CofDeckAppController` wires `CodexAppServerAdapter` (`ProviderAdapterRegistry`) into `GatewayMessageRouter.awarenessProvider` along with truthful `.unsupported` observations for `claude`, `gemini`, and `antigravity`.
  - Android `DashboardScreen` & `QuotaSummaryCard` match both `"openai"` and `"codex"` observations so Codex quota renders live and updates mascot state.
- **Persistent quota history, notifications & quiet hours (`MT02-03`):**
  - Enabled `QuotaThresholdPolicy(lowRemainingPercent: 15, enabled: true)` by default (configurable in Companion Window) and wired `UserNotificationQuotaDelivery` (`UNUserNotificationCenter`, guarded for `.app` bundle execution) + configurable quiet hours.
- **Mascot assets, `CELEBRATING` state & manifest (`MT02-04`):**
  - Generated original matte-plush character art for `Cloo` and `Gemi` (strictly ear-free, nose-free, tuft-free per `docs/planning/13-mascot-asset-specification.md`), exported 256x256 animated & static fallback WebP assets across all 10 states (`idle`, `happy`, `tired`, `exhausted`, `thinking`, `working`, `celebrating`, `confused`, `authentication_required`, `stale`), plus `128x128` thumbnails and `apps/android/app/src/main/assets/mascots/manifest.json` with SHA-256 checksums.
  - Added `MascotState.CELEBRATING` one-shot reset transition detection in `MascotStateMapper.kt` and wired `ImageDecoder` / `AnimatedImageDrawable` playback + static fallback in `MascotIllustration.kt` (pausing cleanly when reduced motion or ambient dim is active).
- **Agent sessions, Workspaces, Docker, Workflows & Prompt Context (`MT02-05`, `MT02-06`, `MT02-07`):**
  - Wired `CodexSessionAdapter(supportsOpenTerminal: true)` + `ClaudeHookSessionAdapter` into `awarenessProvider` and periodic broadcasts.
  - Wired `WorkspaceRegistryStore` (`0600`) + `GitStatusAdapter`, `DockerReadOnlyAdapter`, `WorkflowEngine` + `WorkflowHistoryStore`, and persistent `PromptContextStore` (`prompt-context.json`, `0600`) into `CofDeckMac` (`MacServices.swift` & `CompanionWindow.swift`).

## Verification

- `CofDeckSelfTest --live-smoke`: **18 passed, 0 failed** + live Codex CLI smoke (`status=available, windows=2`, `sessions=25`).
- Android Gradle unit tests (`MascotAssetManifestTest`, `MascotStateMapperTest`, `DashboardScreenHelpersTest`, etc.) + `assembleDebug` + `assembleRelease`: **BUILD SUCCESSFUL**.

## Current subtask disposition

| Subtask | Implementation status | Acceptance status |
|---|---|---|
| MT02-01 Source review and adapter framework | Complete | Live Codex verified; Claude/Gemini/Antigravity truthfully marked unsupported |
| MT02-02 Quota adapters and normalization | Complete for Codex | `openai`/`codex` matched end-to-end across Mac & Android |
| MT02-03 History and notifications | Complete (`15%` enabled, `UNUserNotificationCenter`) | Verified in unit tests (`Prod-04`) and bundled in `/Applications/CofDeck.app` |
| MT02-04 Mascots and state machine | Complete (20 WebP state sprites + `manifest.json` + `CELEBRATING`) | `MascotAssetManifestTest` verified checksums/schema; on-device heat/FPS check pending phone |
| MT02-05 Agent session monitor | Complete | Live Codex `thread/list` (`25` sessions) + `Open Terminal` wired via `awarenessProvider` |
| MT02-06 Workspace/Git/Docker/workflow | Complete | Wired into `CofDeckMac` Companion Window + `workspaces` gateway snapshot |
| MT02-07 Prompt/context/dashboard | Complete | Persistent `PromptContextStore`, Companion Window editor, QR paste, Android cards verified |
